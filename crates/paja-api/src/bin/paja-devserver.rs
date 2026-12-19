//! Kehityspalvelin: sama rajapinta kuin Tauri-sovelluksella, mutta HTTP:n yli. Fronttia voi
//! ajaa tavallisessa selaimessa (`npm run dev` + tämä palvelin), mikä helpottaa käyttöliittymän
//! kehitystä ja automaattisia kuvakaappauksia. Kuuntelee vain osoitteessa 127.0.0.1.
//!
//! `POST /api/<komento>` JSON-argumenteilla → `{"ok": tulos}` tai `{"error": viesti}`.
//! `GET /api/revision` → muutoslaskuri, joka kasvaa, kun tietokanta muuttuu.

use std::sync::atomic::{AtomicU64, Ordering};
use std::sync::Arc;
use std::time::Duration;

use paja_core::{ChangeWatcher, Store};
use serde_json::{json, Value};
use tiny_http::{Header, Method, Response, Server};

fn main() {
    let path = Store::path_from_env();
    let store = Store::open(&path).unwrap_or_else(|e| {
        eprintln!("paja-devserver: couldn’t open {}: {e}", path.display());
        std::process::exit(1);
    });
    let port = std::env::var("PAJA_DEV_PORT").unwrap_or_else(|_| "1421".into());
    let server = Server::http(format!("127.0.0.1:{port}")).expect("palvelimen käynnistys");
    eprintln!(
        "paja-devserver: http://127.0.0.1:{port} ({})",
        path.display()
    );

    let revision = Arc::new(AtomicU64::new(1));
    let counter = revision.clone();
    let _watcher = ChangeWatcher::start(&path, Duration::from_millis(250), move || {
        counter.fetch_add(1, Ordering::SeqCst);
    });

    let json_header = Header::from_bytes("Content-Type", "application/json").unwrap();
    for mut request in server.incoming_requests() {
        let url = request.url().to_string();
        let Some(cmd) = url.strip_prefix("/api/") else {
            let _ = request.respond(Response::empty(404));
            continue;
        };
        let body = if *request.method() == Method::Get && cmd == "revision" {
            json!({"ok": revision.load(Ordering::SeqCst)})
        } else {
            let mut text = String::new();
            let _ = request.as_reader().read_to_string(&mut text);
            let args: Value = serde_json::from_str(&text).unwrap_or(Value::Null);
            match paja_api::dispatch(&store, cmd, args) {
                Ok(value) => json!({"ok": value}),
                Err(error) => json!({"error": error}),
            }
        };
        let _ = request
            .respond(Response::from_string(body.to_string()).with_header(json_header.clone()));
    }
}
