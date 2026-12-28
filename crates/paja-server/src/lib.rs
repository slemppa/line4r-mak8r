//! Pajan palvelin: sama tietokanta Claudelle (MCP Streamable HTTP) ja työpöytäsovellukselle.
//!
//! - `POST /mcp` – MCP. Vastaus on aina JSON, ei SSE-virtaa eikä istuntoja; muut metodit → 405.
//! - `POST /api/<komento>` – `{"ok": tulos}` tai `{"error": viesti}` kuten `paja-devserver`.
//! - `GET /api/revision` – muutoslaskuri, joka kasvaa, kun tietokanta muuttuu.
//! - `GET /health` – ilman avainta.
//! - `GET /` ja sen tiedostot – käyttöliittymä selaimeen, ilman avainta. Vain kun `web` on asetettu.
//! - `POST /session` – kirjautuminen avaimella, `DELETE /session` – uloskirjautuminen. Istunnon
//!   eväste kelpaa vain polkuihin `/api/*`.
//!
//! HTTPS ja julkinen osoite kuuluvat edessä olevalle välityspalvelimelle (ks. `deploy/`).

pub mod auth;
pub mod backup;
pub mod sessions;
pub mod web;

use std::collections::HashSet;
use std::future::Future;
use std::net::{IpAddr, SocketAddr};
use std::path::Path;
use std::sync::atomic::{AtomicU64, Ordering};
use std::sync::Arc;
use std::time::{Duration, SystemTime, UNIX_EPOCH};

use axum::body::{to_bytes, Body};
use axum::extract::{Path as UrlPath, Request, State};
use axum::http::{header, HeaderMap, HeaderValue, Method, StatusCode};
use axum::middleware::{from_fn_with_state, Next};
use axum::response::{IntoResponse, Response};
use axum::routing::{get, post};
use axum::{Extension, Router};
use hyper_util::rt::{TokioIo, TokioTimer};
use hyper_util::server::graceful::GracefulShutdown;
use paja_core::{ChangeWatcher, Store};
use paja_mcp::{McpServer, ToolRegistry};
use serde_json::{json, Value};
use tokio::net::TcpListener;
use tokio::sync::Semaphore;
use tower::ServiceExt;

use auth::{Failures, Key};
use sessions::Sessions;
use web::Web;

/// Suurin pyynnön runko. Pisinkin brief tai dokumentti mahtuu tähän moninkertaisesti.
pub const MAX_BODY: usize = 2 * 1024 * 1024;
/// Kirjautumispyynnön raja: se luetaan ennen kuin avain on tarkistettu.
const MAX_LOGIN_BODY: usize = 4 * 1024;
const MAX_CONNECTIONS: usize = 128;

/// Otsikon `MCP-Protocol-Version` hyväksytyt arvot: `initialize` sopii aina uudemman, ja
/// spesifikaatio käskee olettaa vanhemman, jos otsikko puuttuu.
const PROTOCOL_VERSIONS: [&str; 2] = ["2025-03-26", paja_mcp::server::PROTOCOL_VERSION];

pub struct Options {
    pub key: Key,
    /// Selaimen `Origin`-arvot, jotka hyväksytään. Oletuksena ei yhtään.
    pub allowed_origins: HashSet<String>,
    /// Asiakkaan osoite luetaan `X-Forwarded-For`-otsikosta. Vain välityspalvelimen takana.
    pub trust_proxy: bool,
    /// Vääriä avaimia minuutissa osoitetta kohti ennen vastausta 429.
    pub max_failures: u32,
    pub header_timeout: Duration,
    pub body_timeout: Duration,
    /// Käyttöliittymä ja selainkirjautuminen. Ilman tätä niitä ei ole.
    pub web: Option<Web>,
    pub session_ttl: Duration,
}

impl Options {
    pub fn new(key: Key) -> Options {
        Options {
            key,
            allowed_origins: HashSet::new(),
            trust_proxy: false,
            max_failures: 10,
            header_timeout: Duration::from_secs(30),
            body_timeout: Duration::from_secs(15),
            web: None,
            session_ttl: Duration::from_secs(30 * 24 * 60 * 60),
        }
    }
}

struct App {
    options: Options,
    failures: Failures,
    sessions: Sessions,
    api: Store,
    mcp: McpServer,
    revision: Arc<AtomicU64>,
    _watcher: ChangeWatcher,
}

type Shared = Arc<App>;

/// Pyynnön lähettäjä TCP-yhteyden mukaan.
#[derive(Clone, Copy)]
struct Peer(IpAddr);

pub struct Server {
    app: Shared,
}

impl Server {
    pub fn open(db: &Path, options: Options) -> Result<Server, String> {
        let store = || {
            Store::open(db).map_err(|e| format!("tietokantaa {} ei voi avata: {e}", db.display()))
        };
        let api = store()?;
        let mcp = McpServer {
            tools: ToolRegistry::new(store()?),
        };
        // Oma tiedosto: kirjautuminen ei saa näkyä datan muutoksena eikä päätyä varmuuskopioihin.
        let sessions = Sessions::open(db.with_extension("sessions"), options.session_ttl)?;
        // Laskuri alkaa kellosta, jotta se kasvaa myös palvelimen uudelleenkäynnistyksen yli.
        let start = SystemTime::now()
            .duration_since(UNIX_EPOCH)
            .map_or(1, |d| d.as_millis() as u64);
        let revision = Arc::new(AtomicU64::new(start));
        let counter = revision.clone();
        let watcher = ChangeWatcher::start(db, Duration::from_millis(250), move || {
            counter.fetch_add(1, Ordering::SeqCst);
        });
        Ok(Server {
            app: Arc::new(App {
                failures: Failures::new(options.max_failures, Duration::from_secs(60)),
                options,
                sessions,
                api,
                mcp,
                revision,
                _watcher: watcher,
            }),
        })
    }

    fn router(&self) -> Router {
        Router::new()
            .route(
                "/health",
                get(|| async { json_response(StatusCode::OK, &json!({"ok": true})) }),
            )
            .route("/mcp", post(mcp))
            .route("/session", post(sign_in).delete(sign_out))
            .route("/api/revision", get(revision))
            .route("/api/{cmd}", post(api))
            .fallback(|| async { failure(StatusCode::NOT_FOUND, "Not found") })
            .layer(from_fn_with_state(self.app.clone(), guard))
            .with_state(self.app.clone())
    }

    /// Palvelee, kunnes `shutdown` valmistuu. Kesken olevat pyynnöt ehtivät loppuun.
    pub async fn serve(self, listener: TcpListener, shutdown: impl Future<Output = ()>) {
        let router = self.router();
        let mut http = hyper::server::conn::http1::Builder::new();
        http.timer(TokioTimer::new())
            .header_read_timeout(self.app.options.header_timeout);
        let graceful = GracefulShutdown::new();
        let slots = Arc::new(Semaphore::new(MAX_CONNECTIONS));
        tokio::pin!(shutdown);
        loop {
            let accepted = async {
                let slot = slots.clone().acquire_owned().await;
                (slot, listener.accept().await)
            };
            let (slot, stream, peer) = tokio::select! {
                _ = &mut shutdown => break,
                (slot, accepted) = accepted => match accepted {
                    Ok((stream, peer)) => (slot, stream, peer),
                    Err(e) => {
                        eprintln!("paja-server: yhteyden vastaanotto: {e}");
                        tokio::time::sleep(Duration::from_millis(100)).await;
                        continue;
                    }
                },
            };
            let router = router.clone();
            let service = hyper::service::service_fn(move |request: hyper::Request<_>| {
                let mut request = request.map(Body::new);
                request.extensions_mut().insert(Peer(SocketAddr::ip(&peer)));
                router.clone().oneshot(request)
            });
            let connection = graceful.watch(http.serve_connection(TokioIo::new(stream), service));
            tokio::spawn(async move {
                let _slot = slot;
                let _ = connection.await; // katkennut yhteys ei ole palvelimen virhe
            });
        }
        let _ = tokio::time::timeout(Duration::from_secs(10), graceful.shutdown()).await;
    }
}

/// Tarkistaa alkuperän ja avaimen ennen kuin rungosta luetaan tavuakaan.
async fn guard(State(app): State<Shared>, request: Request, next: Next) -> Response {
    if request.uri().path() == "/health" {
        return next.run(request).await;
    }
    if let Some(web) = &app.options.web {
        let path = request.uri().path();
        if matches!(*request.method(), Method::GET | Method::HEAD) {
            if let Some(response) = web.get(path) {
                return response;
            }
        }
        // `Authorization` ohittaa evästeen: avaimella tulevat pyynnöt käsitellään alempana.
        let bearer = request.headers().contains_key(header::AUTHORIZATION);
        let token = session_token(request.headers());
        let from_browser = token.is_some() || request.headers().contains_key(header::ORIGIN);
        if path == "/session" || (path.starts_with("/api/") && from_browser && !bearer) {
            if !same_origin(&request) {
                return failure(StatusCode::FORBIDDEN, "Origin not allowed");
            }
            let valid = |t: &str| app.sessions.is_valid(&app.options.key.session_hash(t));
            if path == "/session" || token.is_some_and(valid) {
                return next.run(request).await;
            }
            return failure(StatusCode::UNAUTHORIZED, "Signed out");
        }
    }
    let headers = request.headers();
    if let Some(origin) = headers.get(header::ORIGIN) {
        let allowed = origin
            .to_str()
            .is_ok_and(|o| app.options.allowed_origins.contains(o));
        if !allowed {
            return failure(StatusCode::FORBIDDEN, "Origin not allowed");
        }
    }
    let authorization = headers
        .get(header::AUTHORIZATION)
        .and_then(|v| v.to_str().ok());
    if app.options.key.accepts(authorization) {
        return next.run(request).await;
    }

    let ip = client_ip(&app, request.headers(), request.extensions().get());
    // Puuttuva avain ei ole arvaus: asiakkaat kysyvät usein ensin ilman avainta.
    let count = match authorization {
        Some(_) => app.failures.record(ip),
        None => 0,
    };
    wrong_key(&app, ip, count)
}

/// Vastaus väärään avaimeen. `count` on osoitteen yritysten määrä tässä jaksossa.
fn wrong_key(app: &App, ip: IpAddr, count: u32) -> Response {
    let max = app.failures.max();
    if count == 1 || count == max + 1 {
        eprintln!("paja-server: väärä avain osoitteesta {ip} (yritys {count})");
    }
    if count > max {
        let mut response = failure(StatusCode::TOO_MANY_REQUESTS, "Too many failed attempts");
        let seconds = HeaderValue::from(app.failures.window().as_secs());
        response.headers_mut().insert(header::RETRY_AFTER, seconds);
        return response;
    }
    let mut response = failure(StatusCode::UNAUTHORIZED, "Missing or wrong key");
    response
        .headers_mut()
        .insert(header::WWW_AUTHENTICATE, HeaderValue::from_static("Bearer"));
    response
}

/// Selaimen pyyntö tältä sivulta (CSRF-suoja). Kirjoituksissa selain lähettää aina `Origin`-otsikon;
/// saman sivun GET-pyynnöistä se puuttuu.
fn same_origin(request: &Request) -> bool {
    let headers = request.headers();
    let text = |name| headers.get(name).and_then(|v| v.to_str().ok());
    if !headers.contains_key(header::ORIGIN) {
        let site = text(header::HeaderName::from_static("sec-fetch-site"));
        return request.method() == Method::GET && site.is_none_or(|s| s == "same-origin");
    }
    let (Some(origin), Some(host)) = (text(header::ORIGIN), text(header::HOST)) else {
        return false;
    };
    let name = host.rsplit_once(':').map_or(host, |(name, _)| name);
    let scheme = match name {
        "localhost" | "127.0.0.1" => "http://",
        _ => "https://",
    };
    let https = origin.strip_prefix("https://");
    https
        .or_else(|| origin.strip_prefix(scheme))
        .is_some_and(|o| o.eq_ignore_ascii_case(host))
}

fn session_token(headers: &HeaderMap) -> Option<&str> {
    headers
        .get_all(header::COOKIE)
        .iter()
        .filter_map(|v| v.to_str().ok())
        .flat_map(|v| v.split(';'))
        .filter_map(|pair| pair.trim().split_once('='))
        .find(|(name, _)| *name == sessions::COOKIE)
        .map(|(_, value)| value)
}

async fn sign_in(
    State(app): State<Shared>,
    peer: Option<Extension<Peer>>,
    headers: HeaderMap,
    body: Body,
) -> Response {
    let body = match read_json(&app, &headers, body, MAX_LOGIN_BODY).await {
        Ok(body) => body,
        Err(response) => return response,
    };
    let key = body["key"].as_str().unwrap_or_default();
    if !app.options.key.matches(key) {
        let ip = client_ip(&app, &headers, peer.as_deref());
        return wrong_key(&app, ip, app.failures.record(ip));
    }
    let created = blocking({
        let app = app.clone();
        move || {
            app.sessions
                .create(|token| app.options.key.session_hash(token))
        }
    });
    match created.await {
        Ok(Ok(token)) => session_response(&app.sessions.cookie(&token)),
        Ok(Err(e)) => session_failure(&e),
        Err(response) => response,
    }
}

async fn sign_out(State(app): State<Shared>, headers: HeaderMap) -> Response {
    let hash = session_token(&headers).map(|t| app.options.key.session_hash(t));
    let removed = blocking(move || hash.map_or(Ok(()), |hash| app.sessions.remove(&hash)));
    match removed.await {
        Ok(Ok(())) => session_response(&sessions::expired_cookie()),
        Ok(Err(e)) => session_failure(&e),
        Err(response) => response,
    }
}

fn session_response(cookie: &str) -> Response {
    let mut response = json_response(StatusCode::OK, &json!({"ok": null}));
    match HeaderValue::from_str(cookie) {
        Ok(cookie) => {
            response.headers_mut().insert(header::SET_COOKIE, cookie);
            response
        }
        Err(_) => failure(StatusCode::INTERNAL_SERVER_ERROR, "Internal error"),
    }
}

fn session_failure(error: &std::io::Error) -> Response {
    eprintln!("paja-server: istuntojen tallennus: {error}");
    failure(
        StatusCode::INTERNAL_SERVER_ERROR,
        "Couldn’t save the session",
    )
}

fn client_ip(app: &App, headers: &HeaderMap, peer: Option<&Peer>) -> IpAddr {
    let peer = peer.map_or(IpAddr::from([0, 0, 0, 0]), |p| p.0);
    if !app.options.trust_proxy {
        return peer;
    }
    // Viimeinen arvo on oman välityspalvelimen lisäämä; aiemmat voi asiakas keksiä itse.
    headers
        .get_all("x-forwarded-for")
        .iter()
        .next_back()
        .and_then(|v| v.to_str().ok())
        .and_then(|v| v.rsplit(',').next())
        .and_then(|v| v.trim().parse().ok())
        .unwrap_or(peer)
}

async fn mcp(State(app): State<Shared>, headers: HeaderMap, body: Body) -> Response {
    let message = match read_json(&app, &headers, body, MAX_BODY).await {
        Ok(message) => message,
        Err(response) => return response,
    };
    // Versio on sovittu vasta `initialize`-vastauksessa, joten siinä otsikkoa ei tarkisteta.
    if message["method"] != "initialize" {
        if let Some(version) = headers.get("mcp-protocol-version") {
            if !PROTOCOL_VERSIONS.iter().any(|v| version == v) {
                return rpc_failure("Unsupported MCP-Protocol-Version");
            }
        }
    }
    if !message.is_object() {
        return rpc_failure("Expected a single JSON-RPC message");
    }
    // Asiakkaan vastausviestit (id, mutta ei metodia) kuitataan kuten ilmoitukset.
    let is_response = message.get("method").is_none()
        && (message.get("result").is_some() || message.get("error").is_some());
    if is_response {
        return StatusCode::ACCEPTED.into_response();
    }
    match blocking(move || app.mcp.handle(&message)).await {
        Ok(Some(reply)) => json_response(StatusCode::OK, &reply),
        Ok(None) => StatusCode::ACCEPTED.into_response(),
        Err(response) => response,
    }
}

async fn api(
    State(app): State<Shared>,
    UrlPath(cmd): UrlPath<String>,
    headers: HeaderMap,
    body: Body,
) -> Response {
    let args = match read_json(&app, &headers, body, MAX_BODY).await {
        Ok(args) => args,
        Err(response) => return response,
    };
    match blocking(move || paja_api::dispatch(&app.api, &cmd, args)).await {
        Ok(Ok(value)) => json_response(StatusCode::OK, &json!({"ok": value})),
        Ok(Err(error)) => json_response(StatusCode::OK, &json!({"error": error})),
        Err(response) => response,
    }
}

async fn revision(State(app): State<Shared>) -> Response {
    let value = app.revision.load(Ordering::SeqCst);
    json_response(StatusCode::OK, &json!({"ok": value}))
}

/// SQLite-kutsut omassa säikeessä. Odotusta rajaa kannan `busy_timeout`; aikakatkaisua ei ole,
/// koska katkaistu vastaus ei peruisi kirjoitusta ja asiakas luulisi sen epäonnistuneen.
async fn blocking<T: Send + 'static>(
    work: impl FnOnce() -> T + Send + 'static,
) -> Result<T, Response> {
    tokio::task::spawn_blocking(work)
        .await
        .map_err(|_| failure(StatusCode::INTERNAL_SERVER_ERROR, "Internal error"))
}

async fn read_json(
    app: &App,
    headers: &HeaderMap,
    body: Body,
    max: usize,
) -> Result<Value, Response> {
    let is_json = headers
        .get(header::CONTENT_TYPE)
        .and_then(|v| v.to_str().ok())
        .and_then(|v| v.split(';').next())
        .is_some_and(|v| v.trim().eq_ignore_ascii_case("application/json"));
    if !is_json {
        return Err(failure(
            StatusCode::UNSUPPORTED_MEDIA_TYPE,
            "Content-Type must be application/json",
        ));
    }
    let declared = headers
        .get(header::CONTENT_LENGTH)
        .and_then(|v| v.to_str().ok())
        .and_then(|v| v.parse::<usize>().ok());
    let too_large = || failure(StatusCode::PAYLOAD_TOO_LARGE, "Request is too large");
    if declared.is_some_and(|n| n > max) {
        return Err(too_large());
    }
    let bytes = match tokio::time::timeout(app.options.body_timeout, to_bytes(body, max)).await {
        Err(_) => return Err(failure(StatusCode::REQUEST_TIMEOUT, "Request timed out")),
        Ok(Err(_)) => return Err(too_large()),
        Ok(Ok(bytes)) => bytes,
    };
    serde_json::from_slice(&bytes).map_err(|_| {
        let error = json!({"code": -32700, "message": "JSON parse error"});
        json_response(
            StatusCode::BAD_REQUEST,
            &json!({"jsonrpc": "2.0", "id": null, "error": error}),
        )
    })
}

fn rpc_failure(message: &str) -> Response {
    json_response(
        StatusCode::BAD_REQUEST,
        &json!({"jsonrpc": "2.0", "id": null, "error": {"code": -32600, "message": message}}),
    )
}

fn failure(status: StatusCode, message: &str) -> Response {
    json_response(status, &json!({"error": message}))
}

fn json_response(status: StatusCode, body: &Value) -> Response {
    let headers = [
        (header::CONTENT_TYPE, "application/json"),
        (header::CACHE_CONTROL, "no-store"),
    ];
    (status, headers, body.to_string()).into_response()
}
