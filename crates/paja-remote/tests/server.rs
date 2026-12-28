//! Sovelluksen asiakas oikeaa palvelinta vasten.

use paja_remote::{Client, ServerUrl, OFFLINE};
use paja_server::{auth::Key, Options, Server};
use serde_json::{json, Value};

const KEY: &str = "testiavain-0123456789-0123456789-abcdef";

fn with_server(test: impl FnOnce(ServerUrl)) {
    let dir = tempfile::tempdir().unwrap();
    let options = Options::new(Key::new(KEY).unwrap());
    let server = Server::open(&dir.path().join("paja.sqlite"), options).unwrap();
    let runtime = tokio::runtime::Runtime::new().unwrap();
    let listener = runtime
        .block_on(tokio::net::TcpListener::bind("127.0.0.1:0"))
        .unwrap();
    let url = format!("http://{}", listener.local_addr().unwrap());
    runtime.spawn(server.serve(listener, std::future::pending()));
    test(ServerUrl::parse(&url).unwrap());
    runtime.shutdown_background();
}

#[test]
fn commands_and_errors_match_the_local_api() {
    with_server(|url| {
        let client = Client::new(url, KEY).unwrap();
        assert!(client.revision().unwrap() > 0);
        let area = client
            .dispatch("createArea", &json!({"name": "Testi", "key": "TST"}))
            .unwrap();
        assert_eq!(area["key"], "TST");
        // `null` on onnistunut tulos eikä virhe.
        let done = client.dispatch("archiveArea", &json!({"id": area["id"]}));
        assert_eq!(done, Ok(Value::Null));
        let error = client.dispatch("nope", &Value::Null).unwrap_err();
        assert_eq!(error, "Unknown command: nope");
    });
}

#[test]
fn wrong_key_is_reported_as_a_connection_problem() {
    with_server(|url| {
        let client = Client::new(url, "vaara-avain").unwrap();
        let error = client.revision().unwrap_err();
        assert!(
            error.starts_with(OFFLINE) && error.contains("key"),
            "{error}"
        );
        assert!(!error.contains("vaara-avain"));
    });
}

#[test]
fn unreachable_server_is_an_error_not_a_silent_success() {
    let port = std::net::TcpListener::bind("127.0.0.1:0")
        .unwrap()
        .local_addr()
        .unwrap()
        .port();
    let url = ServerUrl::parse(&format!("http://127.0.0.1:{port}")).unwrap();
    let error = Client::new(url, KEY)
        .unwrap()
        .dispatch("createArea", &json!({"name": "Testi", "key": "TST"}))
        .unwrap_err();
    assert_eq!(error, "Not connected: the server can’t be reached");
}

#[test]
fn redirects_are_not_followed() {
    use std::io::{Read, Write};
    let listener = std::net::TcpListener::bind("127.0.0.1:0").unwrap();
    let url = format!("http://{}", listener.local_addr().unwrap());
    let thread = std::thread::spawn(move || {
        let (mut stream, _) = listener.accept().unwrap();
        let _ = stream.read(&mut [0; 4096]);
        let reply = "HTTP/1.1 302 Found\r\nLocation: http://127.0.0.1:1/\r\nContent-Length: 0\r\nConnection: close\r\n\r\n";
        stream.write_all(reply.as_bytes()).unwrap();
    });
    let client = Client::new(ServerUrl::parse(&url).unwrap(), KEY).unwrap();
    let error = client.revision().unwrap_err();
    assert!(error.contains("error 302"), "{error}");
    thread.join().unwrap();
}
