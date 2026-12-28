//! Pajan palvelin: sama tietokanta Claudelle (MCP Streamable HTTP) ja työpöytäsovellukselle.
//!
//! - `POST /mcp` – MCP. Vastaus on aina JSON, ei SSE-virtaa eikä istuntoja; muut metodit → 405.
//! - `POST /api/<komento>` – `{"ok": tulos}` tai `{"error": viesti}` kuten `paja-devserver`.
//! - `GET /api/revision` – muutoslaskuri, joka kasvaa, kun tietokanta muuttuu.
//! - `GET /health` – ainoa polku ilman avainta.
//!
//! HTTPS ja julkinen osoite kuuluvat edessä olevalle välityspalvelimelle (ks. `deploy/`).

pub mod auth;
pub mod backup;

use std::collections::HashSet;
use std::future::Future;
use std::net::{IpAddr, SocketAddr};
use std::path::Path;
use std::sync::atomic::{AtomicU64, Ordering};
use std::sync::Arc;
use std::time::{Duration, SystemTime, UNIX_EPOCH};

use axum::body::{to_bytes, Body};
use axum::extract::{Path as UrlPath, Request, State};
use axum::http::{header, HeaderMap, HeaderValue, StatusCode};
use axum::middleware::{from_fn_with_state, Next};
use axum::response::{IntoResponse, Response};
use axum::routing::{get, post};
use axum::Router;
use hyper_util::rt::{TokioIo, TokioTimer};
use hyper_util::server::graceful::GracefulShutdown;
use paja_core::{ChangeWatcher, Store};
use paja_mcp::{McpServer, ToolRegistry};
use serde_json::{json, Value};
use tokio::net::TcpListener;
use tokio::sync::Semaphore;
use tower::ServiceExt;

use auth::{Failures, Key};

/// Suurin pyynnön runko. Pisinkin brief tai dokumentti mahtuu tähän moninkertaisesti.
pub const MAX_BODY: usize = 2 * 1024 * 1024;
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
        }
    }
}

struct App {
    options: Options,
    failures: Failures,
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
    pub fn open(db: &Path, options: Options) -> paja_core::Result<Server> {
        let api = Store::open(db)?;
        let mcp = McpServer {
            tools: ToolRegistry::new(Store::open(db)?),
        };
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

    let ip = client_ip(&app, &request);
    // Puuttuva avain ei ole arvaus: asiakkaat kysyvät usein ensin ilman avainta.
    let count = match authorization {
        Some(_) => app.failures.record(ip),
        None => 0,
    };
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

fn client_ip(app: &App, request: &Request) -> IpAddr {
    let peer = request
        .extensions()
        .get::<Peer>()
        .map_or(IpAddr::from([0, 0, 0, 0]), |p| p.0);
    if !app.options.trust_proxy {
        return peer;
    }
    // Viimeinen arvo on oman välityspalvelimen lisäämä; aiemmat voi asiakas keksiä itse.
    request
        .headers()
        .get_all("x-forwarded-for")
        .iter()
        .next_back()
        .and_then(|v| v.to_str().ok())
        .and_then(|v| v.rsplit(',').next())
        .and_then(|v| v.trim().parse().ok())
        .unwrap_or(peer)
}

async fn mcp(State(app): State<Shared>, headers: HeaderMap, body: Body) -> Response {
    let message = match read_json(&app, &headers, body).await {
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
    let args = match read_json(&app, &headers, body).await {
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

async fn read_json(app: &App, headers: &HeaderMap, body: Body) -> Result<Value, Response> {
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
    if declared.is_some_and(|n| n > MAX_BODY) {
        return Err(too_large());
    }
    let bytes = match tokio::time::timeout(app.options.body_timeout, to_bytes(body, MAX_BODY)).await
    {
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
