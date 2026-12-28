//! Selain: staattiset tiedostot, kirjautuminen, eväste ja CSRF-suoja.

use std::path::Path;
use std::time::Duration;

use axum::http::Method;
use paja_server::{auth::Key, web::Web, Options, Server};
use serde_json::{json, Value};

const KEY: &str = "testiavain-0123456789-0123456789-abcdef";
const HOST: &str = "paja.example";
const ORIGIN: &str = "https://paja.example";

struct Running {
    url: String,
    stop: Option<tokio::sync::oneshot::Sender<()>>,
    thread: Option<std::thread::JoinHandle<()>>,
}

impl Drop for Running {
    fn drop(&mut self) {
        let _ = self.stop.take().map(|s| s.send(()));
        let _ = self.thread.take().map(|t| t.join());
    }
}

struct Reply {
    status: u16,
    headers: ureq::http::HeaderMap,
    text: String,
}

impl Reply {
    fn header(&self, name: &str) -> &str {
        self.headers.get(name).map_or("", |v| v.to_str().unwrap())
    }

    /// `nimi=arvo` ilman määreitä, kuten selain lähettää sen takaisin.
    fn cookie(&self) -> String {
        let cookie = self.header("set-cookie");
        cookie.split(';').next().unwrap().to_string()
    }
}

fn start(dir: &Path, key: &str, tweak: impl FnOnce(&mut Options)) -> Running {
    let dist = dir.join("dist");
    std::fs::create_dir_all(dist.join("assets")).unwrap();
    let html = "<meta name=csp-nonce content=__CSP_NONCE__>";
    std::fs::write(dist.join("index.html"), html).unwrap();
    std::fs::write(dist.join("assets/app-1a2b.js"), "1").unwrap();
    std::fs::write(dir.join("salaisuus.txt"), "x").unwrap();
    let mut options = Options::new(Key::new(key).unwrap());
    options.web = Some(Web::load(&dist).unwrap());
    tweak(&mut options);
    let server = Server::open(&dir.join("paja.sqlite"), options).unwrap();
    let (stop, stopped) = tokio::sync::oneshot::channel::<()>();
    let (send, receive) = std::sync::mpsc::channel();
    let thread = std::thread::spawn(move || {
        tokio::runtime::Runtime::new().unwrap().block_on(async {
            let listener = tokio::net::TcpListener::bind("127.0.0.1:0").await.unwrap();
            send.send(listener.local_addr().unwrap()).unwrap();
            let stopped = async {
                let _ = stopped.await;
            };
            server.serve(listener, stopped).await;
        });
    });
    Running {
        url: format!("http://{}", receive.recv().unwrap()),
        stop: Some(stop),
        thread: Some(thread),
    }
}

impl Running {
    fn send(&self, method: Method, path: &str, headers: &[(&str, &str)], body: &str) -> Reply {
        let mut request = ureq::http::Request::builder()
            .method(method)
            .uri(format!("{}{path}", self.url))
            .header("Host", HOST)
            .header("Content-Type", "application/json");
        for (name, value) in headers {
            request = request.header(*name, *value);
        }
        let config = ureq::Agent::config_builder()
            .http_status_as_error(false)
            .allow_non_standard_methods(true)
            .build();
        let agent: ureq::Agent = config.into();
        let mut reply = agent.run(request.body(body.to_string()).unwrap()).unwrap();
        Reply {
            status: reply.status().as_u16(),
            headers: reply.headers().clone(),
            text: reply.body_mut().read_to_string().unwrap(),
        }
    }

    fn get(&self, path: &str, headers: &[(&str, &str)]) -> Reply {
        let mut request = ureq::get(format!("{}{path}", self.url)).header("Host", HOST);
        for (name, value) in headers {
            request = request.header(*name, *value);
        }
        let request = request.config().http_status_as_error(false).build();
        let mut reply = request.call().unwrap();
        Reply {
            status: reply.status().as_u16(),
            headers: reply.headers().clone(),
            text: reply.body_mut().read_to_string().unwrap(),
        }
    }

    fn sign_in(&self, key: &str) -> Reply {
        let body = json!({ "key": key }).to_string();
        self.send(Method::POST, "/session", &[("Origin", ORIGIN)], &body)
    }

    /// Käyttöliittymän tavallinen pyyntö.
    fn sidebar(&self, cookie: &str) -> u16 {
        let headers = [("Cookie", cookie), ("Origin", ORIGIN)];
        self.send(Method::POST, "/api/sidebar", &headers, "{}")
            .status
    }
}

#[test]
fn files_are_public_and_locked_down() {
    let dir = tempfile::tempdir().unwrap();
    let server = start(dir.path(), KEY, |_| {});
    let index = server.get("/", &[]);
    assert_eq!(index.status, 200);
    assert_eq!(index.header("cache-control"), "no-store");
    assert_eq!(index.header("x-content-type-options"), "nosniff");
    let csp = index.header("content-security-policy");
    assert!(csp.contains("default-src 'none'") && csp.contains("frame-ancestors 'none'"));
    assert!(!csp.contains("unsafe"), "{csp}");
    let nonce = csp
        .split("'nonce-")
        .nth(1)
        .unwrap()
        .split('\'')
        .next()
        .unwrap();
    assert!(index.text.contains(nonce) && nonce.len() == 32);
    assert_ne!(server.get("/", &[]).text, index.text);

    let script = server.get("/assets/app-1a2b.js", &[]);
    assert_eq!((script.status, script.text.as_str()), (200, "1"));
    assert!(script.header("content-type").starts_with("text/javascript"));
    assert!(script.header("cache-control").contains("immutable"));
    for path in [
        "/../salaisuus.txt",
        "/%2e%2e/salaisuus.txt",
        "/salaisuus.txt",
        "/index.html",
    ] {
        assert_eq!(server.get(path, &[]).status, 401, "{path}");
    }
}

#[test]
fn signing_in_and_out() {
    let dir = tempfile::tempdir().unwrap();
    let server = start(dir.path(), KEY, |_| {});
    assert_eq!(server.sidebar("a=b"), 401);
    let reply = server.sign_in(KEY);
    assert_eq!(reply.status, 200, "{}", reply.text);
    let set = reply.header("set-cookie");
    for part in [
        "__Host-paja=",
        "HttpOnly",
        "Secure",
        "SameSite=Strict",
        "Path=/",
        "Max-Age=2592000",
    ] {
        assert!(set.contains(part), "{set}");
    }
    let cookie = reply.cookie();
    assert_eq!(server.sidebar(&cookie), 200);
    assert_eq!(server.sidebar(&format!("muu=1; {cookie}")), 200);
    assert_eq!(
        server.get("/api/revision", &[("Cookie", &cookie)]).status,
        200
    );

    // Levyllä on vain tiiviste.
    let stored = std::fs::read_to_string(dir.path().join("paja.sessions")).unwrap();
    let token = cookie.split_once('=').unwrap().1;
    assert!(token.len() == 64 && !stored.contains(token) && !stored.contains(KEY));

    let other = server.sign_in(KEY).cookie();
    let headers = [("Cookie", cookie.as_str()), ("Origin", ORIGIN)];
    let out = server.send(Method::DELETE, "/session", &headers, "");
    assert_eq!(out.status, 200);
    assert!(out.header("set-cookie").contains("Max-Age=0"));
    assert_eq!(server.sidebar(&cookie), 401);
    assert_eq!(
        server.sidebar(&other),
        200,
        "toinen laite jää kirjautuneeksi"
    );
}

#[test]
fn wrong_keys_share_the_throttle() {
    let dir = tempfile::tempdir().unwrap();
    let server = start(dir.path(), KEY, |o| o.max_failures = 3);
    assert_eq!(server.sign_in("").status, 401);
    let wrong = server.sign_in("väärä");
    assert_eq!((wrong.status, wrong.header("set-cookie")), (401, ""));
    let bearer = [("Authorization", "Bearer nope")];
    assert_eq!(server.get("/api/revision", &bearer).status, 401);
    assert_eq!(server.sign_in("väärä").status, 429);
    assert_eq!(server.sign_in(KEY).status, 200, "oikea avain toimii silti");
    let long = json!({ "key": "a".repeat(5000) }).to_string();
    let reply = server.send(Method::POST, "/session", &[("Origin", ORIGIN)], &long);
    assert_eq!(reply.status, 413);
}

#[test]
fn cookie_requests_must_come_from_the_same_origin() {
    let dir = tempfile::tempdir().unwrap();
    let server = start(dir.path(), KEY, |o| {
        o.allowed_origins.insert("https://ok.example".into());
    });
    let cookie = server.sign_in(KEY).cookie();
    let post = |path, headers: &[(&str, &str)], body: &str| {
        server.send(Method::POST, path, headers, body).status
    };
    let login = json!({ "key": KEY }).to_string();
    let foreign = [
        "https://evil.example",
        "https://muu.paja.example",
        "https://paja.example.evil.example",
        "https://paja.example:8443",
        "http://paja.example",
        "https://ok.example", // sallittu vain avaimella
        "null",
    ];
    for origin in foreign {
        let headers = [("Cookie", cookie.as_str()), ("Origin", origin)];
        assert_eq!(post("/api/sidebar", &headers, "{}"), 403, "{origin}");
        assert_eq!(
            server.get("/api/revision", &headers).status,
            403,
            "{origin}"
        );
        assert_eq!(post("/session", &headers[1..], &login), 403, "{origin}");
        assert_eq!(
            server.send(Method::DELETE, "/session", &headers, "").status,
            403
        );
    }
    let only_cookie = [("Cookie", cookie.as_str())];
    assert_eq!(
        post("/api/sidebar", &only_cookie, "{}"),
        403,
        "Origin puuttuu"
    );
    let cross = [only_cookie[0], ("Sec-Fetch-Site", "same-site")];
    assert_eq!(server.get("/api/revision", &cross).status, 403);
    assert_eq!(server.sidebar(&cookie), 200);
}

#[test]
fn cookie_does_not_open_mcp() {
    let dir = tempfile::tempdir().unwrap();
    let server = start(dir.path(), KEY, |_| {});
    let cookie = server.sign_in(KEY).cookie();
    let ping = json!({"jsonrpc": "2.0", "id": 1, "method": "ping"}).to_string();
    let mcp = |headers: &[(&str, &str)]| server.send(Method::POST, "/mcp", headers, &ping).status;
    assert_eq!(mcp(&[("Cookie", &cookie)]), 401);
    assert_eq!(mcp(&[("Cookie", &cookie), ("Origin", ORIGIN)]), 403);
    let bearer = format!("Bearer {KEY}");
    assert_eq!(mcp(&[("Authorization", &bearer)]), 200);
    // Avaimella tuleva pyyntö toimii kuten ennen: väärää avainta ei paikata evästeellä.
    let both = [
        ("Cookie", cookie.as_str()),
        ("Authorization", "Bearer nope"),
    ];
    assert_eq!(server.get("/api/revision", &both).status, 401);
    let origin = [("Authorization", bearer.as_str()), ("Origin", ORIGIN)];
    assert_eq!(
        server
            .send(Method::POST, "/api/sidebar", &origin, "{}")
            .status,
        403
    );
}

#[test]
fn sessions_expire() {
    let dir = tempfile::tempdir().unwrap();
    let server = start(dir.path(), KEY, |o| o.session_ttl = Duration::from_secs(2));
    let cookie = server.sign_in(KEY).cookie();
    assert_eq!(server.sidebar(&cookie), 200);
    std::thread::sleep(Duration::from_millis(2100));
    assert_eq!(server.sidebar(&cookie), 401);
}

#[test]
fn sessions_survive_a_restart_but_not_a_new_key() {
    let dir = tempfile::tempdir().unwrap();
    let server = start(dir.path(), KEY, |_| {});
    let cookie = server.sign_in(KEY).cookie();
    drop(server);
    let server = start(dir.path(), KEY, |_| {});
    assert_eq!(server.sidebar(&cookie), 200);
    drop(server);
    let server = start(dir.path(), &KEY.replace("testi", "uusi-"), |_| {});
    assert_eq!(server.sidebar(&cookie), 401);
    drop(server);
    std::fs::write(dir.path().join("paja.sessions"), "rikki").unwrap();
    let server = start(dir.path(), KEY, |_| {});
    assert_eq!(server.sidebar(&cookie), 401);
    assert_eq!(server.sign_in(KEY).status, 200);
}

#[test]
fn without_the_ui_there_is_no_sign_in() {
    let dir = tempfile::tempdir().unwrap();
    let server = start(dir.path(), KEY, |o| o.web = None);
    assert_eq!(server.get("/", &[]).status, 401);
    assert_eq!(server.sign_in(KEY).status, 403);
    let _: Value = serde_json::from_str(&server.get("/health", &[]).text).unwrap();
}
