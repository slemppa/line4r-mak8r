//! Yhteys Pajan palvelimeen. Sovellus käyttää tätä paikallisen kannan sijasta, kun palvelimen
//! osoite ja avain on asetettu. Mitään ei jonoteta eikä tallenneta välimuistiin: jos palvelin ei
//! vastaa, kutsu epäonnistuu ja käyttäjä näkee sen.

use std::time::Duration;

use serde_json::Value;
use url::{Host, Url};

/// Yhteysvirheiden alku. Frontti erottaa sen avulla yhteysvirheen komennon omasta virheestä.
pub const OFFLINE: &str = "Not connected: ";

/// Sama raja kuin palvelimella (`paja_server::MAX_BODY`).
const MAX_BODY: usize = 2 * 1024 * 1024;
const MAX_REPLY: u64 = 64 * 1024 * 1024;

/// Palvelimen osoite muodossa `https://nimi[:portti]`.
#[derive(Clone, Debug, PartialEq, Eq)]
pub struct ServerUrl(String);

impl ServerUrl {
    /// Hyväksyy vain https-osoitteen; http käy ainoastaan samalle koneelle, koska avain
    /// kulkisi muuten verkossa selkotekstinä.
    pub fn parse(text: &str) -> Result<ServerUrl, String> {
        let url = Url::parse(text.trim())
            .map_err(|_| "Enter the full address, e.g. https://paja.example.com".to_string())?;
        let local = match url.host() {
            Some(Host::Domain(name)) => name == "localhost",
            Some(Host::Ipv4(ip)) => ip.is_loopback(),
            Some(Host::Ipv6(ip)) => ip.is_loopback(),
            None => false,
        };
        match url.scheme() {
            "https" => {}
            "http" if local => {}
            _ => return Err("The address must start with https://".into()),
        }
        let plain = url.username().is_empty()
            && url.password().is_none()
            && url.query().is_none()
            && url.fragment().is_none()
            && url.path() == "/";
        if !plain {
            return Err("Enter only the server address, without a path or key".into());
        }
        Ok(ServerUrl(url.origin().ascii_serialization()))
    }

    pub fn as_str(&self) -> &str {
        &self.0
    }
}

pub struct Client {
    url: ServerUrl,
    authorization: String,
    agent: ureq::Agent,
}

impl Client {
    pub fn new(url: ServerUrl, key: &str) -> Result<Client, String> {
        let key = key.trim();
        if key.is_empty() || !key.bytes().all(|b| b.is_ascii_graphic()) {
            return Err("The key is missing or contains characters that aren’t allowed".into());
        }
        let config = ureq::Agent::config_builder()
            .http_status_as_error(false)
            // Uudelleenohjausta ei seurata, eikä välityspalvelinta lueta ympäristöstä: avain
            // menee vain asetettuun osoitteeseen.
            .max_redirects(0)
            .max_redirects_will_error(false)
            .proxy(None)
            .timeout_connect(Some(Duration::from_secs(5)))
            .timeout_global(Some(Duration::from_secs(20)))
            .build();
        Ok(Client {
            url,
            authorization: format!("Bearer {key}"),
            agent: config.into(),
        })
    }

    pub fn url(&self) -> &ServerUrl {
        &self.url
    }

    /// Ajaa komennon palvelimella. Sama tulos ja samat virheviestit kuin `paja_api::dispatch`.
    pub fn dispatch(&self, cmd: &str, args: &Value) -> Result<Value, String> {
        if cmd.is_empty() || !cmd.bytes().all(|b| b.is_ascii_alphanumeric()) {
            return Err(format!("Unknown command: {cmd}"));
        }
        let body = args.to_string();
        if body.len() > MAX_BODY {
            return Err("This is too large to save on the server (2 MB at most)".into());
        }
        let reply = self
            .agent
            .post(format!("{}/api/{cmd}", self.url.0))
            .header("Authorization", &self.authorization)
            .header("Content-Type", "application/json")
            .send(body);
        read(reply)
    }

    /// Palvelimen muutoslaskuri. Samalla paras yhteyden testi: vaatii oikean avaimen.
    pub fn revision(&self) -> Result<u64, String> {
        let reply = self
            .agent
            .get(format!("{}/api/revision", self.url.0))
            .header("Authorization", &self.authorization)
            .call();
        read(reply)?.as_u64().ok_or_else(not_paja)
    }
}

type Reply = Result<ureq::http::Response<ureq::Body>, ureq::Error>;

fn read(reply: Reply) -> Result<Value, String> {
    let mut reply = reply.map_err(|e| offline(&explain(&e)))?;
    match reply.status().as_u16() {
        200 => {}
        401 | 403 => return Err(offline("the server didn’t accept the key")),
        413 => return Err("This is too large to save on the server".into()),
        429 => return Err(offline("too many attempts with a wrong key, wait a minute")),
        status => return Err(offline(&format!("the server answered with error {status}"))),
    }
    let text = reply
        .body_mut()
        .with_config()
        .limit(MAX_REPLY)
        .read_to_string()
        .map_err(|e| offline(&explain(&e)))?;
    let mut body: Value = serde_json::from_str(&text).map_err(|_| not_paja())?;
    if let Some(error) = body.get("error").and_then(Value::as_str) {
        return Err(error.to_string());
    }
    body.get_mut("ok").map(Value::take).ok_or_else(not_paja)
}

fn explain(error: &ureq::Error) -> String {
    use ureq::{Error, Timeout};
    match error {
        Error::HostNotFound => "the server address wasn’t found".into(),
        Error::ConnectionFailed | Error::Timeout(Timeout::Connect | Timeout::Resolve) => {
            "the server can’t be reached".into()
        }
        Error::Io(e) if e.kind() == std::io::ErrorKind::ConnectionRefused => {
            "the server can’t be reached".into()
        }
        Error::Rustls(_) | Error::Tls(_) => "the server’s certificate isn’t valid".into(),
        // Pyyntö on voinut ehtiä perille, joten viesti ei väitä, ettei mitään tallentunut.
        _ => "the connection broke before the server answered".into(),
    }
}

fn offline(reason: &str) -> String {
    format!("{OFFLINE}{reason}")
}

fn not_paja() -> String {
    offline("the address answered, but it isn’t a Paja server")
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn only_https_or_this_computer() {
        let ok = |text: &str| ServerUrl::parse(text).unwrap().0;
        assert_eq!(
            ok(" https://Paja.example.com/ "),
            "https://paja.example.com"
        );
        assert_eq!(
            ok("https://paja.example.com:8443"),
            "https://paja.example.com:8443"
        );
        assert_eq!(ok("http://localhost:8421"), "http://localhost:8421");
        assert_eq!(ok("http://127.0.0.1:8421"), "http://127.0.0.1:8421");
        assert_eq!(ok("http://[::1]:8421"), "http://[::1]:8421");
        for bad in [
            "",
            "paja.example.com",
            "http://paja.example.com",
            "http://localhost.example.com",
            "http://192.168.1.2",
            "ftp://localhost",
            "https://user:pass@paja.example.com",
            "https://paja.example.com/mcp",
            "https://paja.example.com/?key=x",
        ] {
            assert!(ServerUrl::parse(bad).is_err(), "{bad}");
        }
    }

    #[test]
    fn bad_keys_and_commands_never_leave_the_computer() {
        let url = ServerUrl::parse("http://127.0.0.1:1").unwrap();
        assert!(Client::new(url.clone(), " ").is_err());
        assert!(Client::new(url.clone(), "a\nb").is_err());
        let client = Client::new(url, "x").unwrap();
        for cmd in ["", "../mcp", "a?b"] {
            let error = client.dispatch(cmd, &Value::Null).unwrap_err();
            assert!(error.starts_with("Unknown command"), "{cmd}");
        }
    }
}
