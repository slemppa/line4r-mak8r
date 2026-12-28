//! Käyttöliittymän staattiset tiedostot (`desktop/dist`). Luetaan muistiin käynnistyksessä, joten
//! pyynnön polku ei koskaan osoita levylle.

use std::collections::HashMap;
use std::path::Path;

use axum::body::{Body, Bytes};
use axum::http::{header, HeaderName, HeaderValue};
use axum::response::Response;

use crate::sessions::random_hex;

/// Paikka, johon `index.html`:ssä tulee pyyntökohtainen nonce.
const NONCE: &str = "__CSP_NONCE__";

struct Asset {
    content_type: &'static str,
    cache: &'static str,
    body: Bytes,
}

pub struct Web {
    index: String,
    assets: HashMap<String, Asset>,
}

impl Web {
    pub fn load(dir: &Path) -> Result<Web, String> {
        let error =
            |e: std::io::Error| format!("käyttöliittymää {} ei voi lukea: {e}", dir.display());
        let mut assets = HashMap::new();
        collect(dir, "", &mut assets).map_err(error)?;
        let index = assets
            .remove("/index.html")
            .and_then(|a| String::from_utf8(a.body.into()).ok())
            .ok_or_else(|| format!("{}/index.html puuttuu", dir.display()))?;
        Ok(Web { index, assets })
    }

    pub fn get(&self, path: &str) -> Option<Response> {
        if path == "/" {
            let nonce = random_hex::<16>();
            let html = self.index.replace(NONCE, &nonce);
            // Dialogikirjasto lisää sivulle oman <style>-elementin, siksi nonce.
            let style = format!("'self' 'nonce-{nonce}'");
            return Some(respond(
                "text/html; charset=utf-8",
                "no-store",
                &style,
                html.into(),
            ));
        }
        let asset = self.assets.get(path)?;
        let body = asset.body.clone().into();
        Some(respond(asset.content_type, asset.cache, "'self'", body))
    }
}

fn collect(dir: &Path, prefix: &str, out: &mut HashMap<String, Asset>) -> std::io::Result<()> {
    for entry in std::fs::read_dir(dir)? {
        let entry = entry?;
        let path = format!("{prefix}/{}", entry.file_name().to_string_lossy());
        if entry.file_type()?.is_dir() {
            collect(&entry.path(), &path, out)?;
            continue;
        }
        let asset = Asset {
            content_type: content_type(&path),
            // Vite lisää assets-kansion nimiin tiivisteen, joten sisältö ei muutu nimen alla.
            cache: if path.starts_with("/assets/") {
                "public, max-age=31536000, immutable"
            } else {
                "public, max-age=3600"
            },
            body: std::fs::read(entry.path())?.into(),
        };
        out.insert(path, asset);
    }
    Ok(())
}

fn content_type(path: &str) -> &'static str {
    match path.rsplit('.').next().unwrap_or_default() {
        "html" => "text/html; charset=utf-8",
        "js" => "text/javascript; charset=utf-8",
        "css" => "text/css; charset=utf-8",
        "svg" => "image/svg+xml",
        "png" => "image/png",
        "woff2" => "font/woff2",
        "webmanifest" => "application/manifest+json",
        _ => "application/octet-stream",
    }
}

fn respond(content_type: &'static str, cache: &'static str, style: &str, body: Body) -> Response {
    let csp = format!(
        "default-src 'none'; script-src 'self'; style-src {style}; font-src 'self'; \
         img-src 'self' data:; connect-src 'self'; manifest-src 'self'; form-action 'self'; \
         base-uri 'none'; frame-ancestors 'none'"
    );
    let mut response = Response::new(body);
    let headers = response.headers_mut();
    if let Ok(csp) = HeaderValue::from_str(&csp) {
        headers.insert(header::CONTENT_SECURITY_POLICY, csp);
    }
    let fixed: [(HeaderName, &'static str); 5] = [
        (header::CONTENT_TYPE, content_type),
        (header::CACHE_CONTROL, cache),
        (header::X_CONTENT_TYPE_OPTIONS, "nosniff"),
        (header::X_FRAME_OPTIONS, "DENY"),
        (header::REFERRER_POLICY, "no-referrer"),
    ];
    for (name, value) in fixed {
        headers.insert(name, HeaderValue::from_static(value));
    }
    response
}
