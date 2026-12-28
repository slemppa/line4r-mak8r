use std::io::{Read, Write};
use std::net::{SocketAddr, TcpStream};
use std::time::{Duration, Instant};

use paja_server::{auth::Key, Options, Server, MAX_BODY};
use serde_json::{json, Value};

const KEY: &str = "testiavain-0123456789-0123456789-abcdef";

struct Running {
    address: SocketAddr,
    agent: ureq::Agent,
    stop: Option<tokio::sync::oneshot::Sender<()>>,
    thread: Option<std::thread::JoinHandle<()>>,
    _dir: tempfile::TempDir,
}

impl Drop for Running {
    fn drop(&mut self) {
        let _ = self.stop.take().map(|s| s.send(()));
        self.agent = ureq::agent(); // sulkee avoimet yhteydet
        let _ = self.thread.take().map(|t| t.join());
    }
}

fn start(tweak: impl FnOnce(&mut Options)) -> Running {
    let dir = tempfile::tempdir().unwrap();
    let mut options = Options::new(Key::new(KEY).unwrap());
    tweak(&mut options);
    let server = Server::open(&dir.path().join("paja.sqlite"), options).unwrap();
    let (stop, stopped) = tokio::sync::oneshot::channel();
    let (send, receive) = std::sync::mpsc::channel();
    let thread = std::thread::spawn(move || {
        tokio::runtime::Runtime::new().unwrap().block_on(async {
            let listener = tokio::net::TcpListener::bind("127.0.0.1:0").await.unwrap();
            send.send(listener.local_addr().unwrap()).unwrap();
            server
                .serve(listener, async {
                    let _ = stopped.await;
                })
                .await;
        });
    });
    let config = ureq::Agent::config_builder()
        .http_status_as_error(false)
        .build();
    Running {
        address: receive.recv().unwrap(),
        agent: config.into(),
        stop: Some(stop),
        thread: Some(thread),
        _dir: dir,
    }
}

type Reply = (u16, String);

impl Running {
    fn url(&self, path: &str) -> String {
        format!("http://{}{path}", self.address)
    }

    fn get(&self, path: &str, headers: &[(&str, &str)]) -> Reply {
        let mut request = self.agent.get(self.url(path));
        for (name, value) in headers {
            request = request.header(*name, *value);
        }
        let mut response = request.call().unwrap();
        let text = response.body_mut().read_to_string().unwrap();
        (response.status().as_u16(), text)
    }

    fn post(&self, path: &str, headers: &[(&str, &str)], body: &str) -> Reply {
        let mut request = self
            .agent
            .post(self.url(path))
            .header("Content-Type", "application/json");
        for (name, value) in headers {
            request = request.header(*name, *value);
        }
        let mut response = request.send(body).unwrap();
        let text = response.body_mut().read_to_string().unwrap();
        (response.status().as_u16(), text)
    }

    fn authed(&self, path: &str, body: Value) -> (u16, Value) {
        let (status, text) = self.post(path, &[("Authorization", &bearer())], &body.to_string());
        (status, serde_json::from_str(&text).unwrap_or(Value::Null))
    }

    fn revision(&self) -> u64 {
        let (status, text) = self.get("/api/revision", &[("Authorization", &bearer())]);
        assert_eq!(status, 200);
        serde_json::from_str::<Value>(&text).unwrap()["ok"]
            .as_u64()
            .unwrap()
    }
}

fn bearer() -> String {
    format!("Bearer {KEY}")
}

fn rpc(id: u32, method: &str, params: Value) -> Value {
    json!({"jsonrpc": "2.0", "id": id, "method": method, "params": params})
}

#[test]
fn health_is_open_and_says_nothing_else() {
    let server = start(|_| {});
    assert_eq!(server.get("/health", &[]), (200, r#"{"ok":true}"#.into()));
}

#[test]
fn everything_else_needs_the_right_key() {
    let server = start(|_| {});
    let wrong = [(
        "Authorization",
        "Bearer testiavain-0123456789-0123456789-abcdeX",
    )];
    for path in ["/mcp", "/api/sidebar"] {
        assert_eq!(server.post(path, &[], "{}").0, 401, "{path}");
        assert_eq!(server.post(path, &wrong, "{}").0, 401, "{path}");
    }
    for path in ["/", "/api/revision", "/mcp", "/health/x", "/ei-ole"] {
        assert_eq!(server.get(path, &[]).0, 401, "{path}");
    }
    // Avain ei kelpaa osoitteessa.
    assert_eq!(server.get(&format!("/api/revision?key={KEY}"), &[]).0, 401);
    assert_eq!(server.authed("/api/sidebar", json!({})).0, 200);
    let ok = [("Authorization", bearer())];
    let ok = [(ok[0].0, ok[0].1.as_str())];
    assert_eq!(server.get("/ei-ole", &ok).0, 404);
}

#[test]
fn wrong_keys_are_throttled_but_the_right_key_still_works() {
    let server = start(|o| o.max_failures = 3);
    let wrong = [("Authorization", "Bearer nope")];
    for _ in 0..3 {
        assert_eq!(server.get("/api/revision", &wrong).0, 401);
    }
    assert_eq!(server.get("/api/revision", &wrong).0, 429);
    server.revision();
}

#[test]
fn proxy_address_is_used_only_when_trusted() {
    let forwarded = |ip| [("Authorization", "Bearer nope"), ("X-Forwarded-For", ip)];
    let trusting = start(|o| (o.max_failures, o.trust_proxy) = (1, true));
    // Keksitty alku ei auta: vain viimeinen osoite ratkaisee.
    assert_eq!(
        trusting.get("/mcp", &forwarded("9.9.9.1, 192.0.2.1")).0,
        401
    );
    assert_eq!(
        trusting.get("/mcp", &forwarded("9.9.9.2, 192.0.2.1")).0,
        429
    );
    assert_eq!(trusting.get("/mcp", &forwarded("192.0.2.2")).0, 401);
    let direct = start(|o| o.max_failures = 1);
    assert_eq!(direct.get("/mcp", &forwarded("192.0.2.1")).0, 401);
    assert_eq!(direct.get("/mcp", &forwarded("192.0.2.2")).0, 429);
}

#[test]
fn foreign_origins_are_rejected() {
    let server = start(|o| {
        o.allowed_origins.insert("https://ok.example".into());
    });
    let auth = bearer();
    let ping = rpc(1, "ping", json!({})).to_string();
    let with = |origin| [("Authorization", auth.as_str()), ("Origin", origin)];
    assert_eq!(
        server.post("/mcp", &with("https://evil.example"), &ping).0,
        403
    );
    assert_eq!(server.post("/mcp", &with("null"), &ping).0, 403);
    assert_eq!(
        server.post("/mcp", &with("https://ok.example"), &ping).0,
        200
    );
}

#[test]
fn mcp_session_over_http() {
    let server = start(|_| {});
    let hello = json!({"protocolVersion": "2025-11-25", "capabilities": {}, "clientInfo": {"name": "t", "version": "1"}});
    let (status, init) = server.authed("/mcp", rpc(1, "initialize", hello));
    assert_eq!(status, 200);
    assert_eq!(init["result"]["protocolVersion"], "2025-06-18");
    assert_eq!(init["result"]["serverInfo"]["name"], "paja");

    let auth = bearer();
    let note = json!({"jsonrpc": "2.0", "method": "notifications/initialized"}).to_string();
    let headers = [
        ("Authorization", auth.as_str()),
        ("MCP-Protocol-Version", "2025-06-18"),
    ];
    assert_eq!(server.post("/mcp", &headers, &note), (202, String::new()));

    let (_, list) = server.authed("/mcp", rpc(2, "tools/list", json!({})));
    assert_eq!(list["result"]["tools"].as_array().unwrap().len(), 20);

    let call = |id, name: &str, args| {
        let params = json!({"name": name, "arguments": args});
        let (status, reply) = server.authed("/mcp", rpc(id, "tools/call", params));
        assert_eq!((status, &reply["id"]), (200, &json!(id)));
        assert_eq!(reply["result"].get("isError"), None, "{reply}");
        reply["result"]["content"][0]["text"]
            .as_str()
            .unwrap()
            .to_string()
    };
    call(3, "create_area", json!({"name": "Testi", "key": "TST"}));
    call(4, "create_issue", json!({"area": "TST", "title": "Hei"}));
    assert!(call(5, "list_issues", json!({})).contains("TST-1"));

    // Sama data näkyy sovelluksen rajapinnassa.
    let (_, issues) = server.authed("/api/issues", json!({"tab": "all"}));
    assert_eq!(
        issues["ok"][0]["issues"][0]["issue"]["title"], "Hei",
        "{issues}"
    );
}

#[test]
fn mcp_rejects_what_the_spec_rejects() {
    let server = start(|_| {});
    let auth = bearer();
    let key = [("Authorization", auth.as_str())];
    assert_eq!(server.get("/mcp", &key).0, 405);
    assert_eq!(server.post("/mcp", &key, "ei jsonia").0, 400);
    assert_eq!(server.post("/mcp", &key, "[]").0, 400);
    let old = [key[0], ("MCP-Protocol-Version", "1999-01-01")];
    let ping = rpc(1, "ping", json!({})).to_string();
    assert_eq!(server.post("/mcp", &old, &ping).0, 400);
    let reply = json!({"jsonrpc": "2.0", "id": 1, "result": {}}).to_string();
    assert_eq!(server.post("/mcp", &key, &reply).0, 202);
    let mut form = server
        .agent
        .post(server.url("/mcp"))
        .header("Authorization", &auth)
        .header("Content-Type", "text/plain")
        .send(&ping)
        .unwrap();
    assert_eq!(form.status().as_u16(), 415);
    let _ = form.body_mut().read_to_string();
}

#[test]
fn api_commands_and_errors() {
    let server = start(|_| {});
    let (status, area) = server.authed("/api/createArea", json!({"name": "Testi", "key": "TST"}));
    assert_eq!((status, &area["ok"]["key"]), (200, &json!("TST")));
    let (status, error) = server.authed("/api/nope", json!({}));
    assert_eq!(status, 200);
    assert!(error["error"].as_str().unwrap().contains("Unknown command"));
}

#[test]
fn revision_grows_when_something_is_written() {
    let server = start(|_| {});
    let before = server.revision();
    server.authed("/api/sidebar", json!({}));
    std::thread::sleep(Duration::from_millis(600));
    assert_eq!(server.revision(), before);
    server.authed("/api/createArea", json!({"name": "Testi", "key": "TST"}));
    let deadline = Instant::now() + Duration::from_secs(5);
    while server.revision() <= before {
        assert!(Instant::now() < deadline, "laskuri ei kasvanut");
        std::thread::sleep(Duration::from_millis(50));
    }
}

/// Raakapyyntö: palauttaa vastauksen tilarivin.
fn raw(server: &Running, request: &str) -> String {
    let mut stream = TcpStream::connect(server.address).unwrap();
    stream
        .set_read_timeout(Some(Duration::from_secs(5)))
        .unwrap();
    stream.write_all(request.as_bytes()).unwrap();
    let mut reply = String::new();
    let _ = stream.read_to_string(&mut reply);
    reply.lines().next().unwrap_or("").to_string()
}

#[test]
fn too_large_requests_are_rejected() {
    let server = start(|_| {});
    let head = format!(
        "POST /api/sidebar HTTP/1.1\r\nHost: x\r\nConnection: close\r\nAuthorization: {}\r\nContent-Type: application/json\r\n",
        bearer()
    );
    let declared = format!("{head}Content-Length: {}\r\n\r\n", MAX_BODY + 1);
    assert!(raw(&server, &declared).contains("413"));
    // Ilman ilmoitettua pituutta raja tulee vastaan luettaessa.
    let chunk = format!(
        "{head}Transfer-Encoding: chunked\r\n\r\n{:x}\r\n{}",
        MAX_BODY + 1,
        "a".repeat(MAX_BODY + 1)
    );
    assert!(raw(&server, &chunk).contains("413"));
}

#[test]
fn slow_requests_time_out() {
    let server = start(|o| {
        o.header_timeout = Duration::from_millis(200);
        o.body_timeout = Duration::from_millis(200);
    });
    let head = format!(
        "POST /mcp HTTP/1.1\r\nHost: x\r\nConnection: close\r\nAuthorization: {}\r\nContent-Type: application/json\r\nContent-Length: 10\r\n\r\n{{",
        bearer()
    );
    assert!(raw(&server, &head).contains("408"));
    let started = Instant::now();
    raw(&server, "POST /mcp HTTP/1.1\r\nHost:");
    assert!(started.elapsed() < Duration::from_secs(3));
}
