//! Valinta paikallisen kannan ja palvelimen välillä.
//!
//! Osoite on tiedostossa `server.json` sovelluksen asetuskansiossa ja avain käyttöjärjestelmän
//! avainsäilössä. Jos palvelin on asetettu mutta sen asetuksia ei voi lukea, sovellus näyttää
//! virheen eikä palaa itsestään paikalliseen kantaan: muuten kirjoitukset menisivät väärään
//! paikkaan.

use std::path::{Path, PathBuf};
use std::sync::{Arc, Mutex, MutexGuard};
use std::time::Duration;

use paja_remote::{Client, ServerUrl, OFFLINE};
use serde::Serialize;
use serde_json::{json, Value};

const KEYRING_SERVICE: &str = "com.paja.app.server";
const POLL: Duration = Duration::from_secs(2);
const POLL_OFFLINE: Duration = Duration::from_secs(5);

#[derive(Clone)]
enum Backend {
    Local,
    Server(Arc<Client>),
    /// Palvelin on asetettu, mutta osoitetta tai avainta ei saatu luettua.
    Broken {
        url: Option<String>,
        reason: String,
    },
}

#[derive(Clone, Serialize, PartialEq)]
#[serde(rename_all = "camelCase")]
pub struct Status {
    mode: &'static str,
    url: Option<String>,
    /// Viimeisin yhteysvirhe; `None`, kun kaikki on kunnossa.
    error: Option<String>,
}

struct Inner {
    backend: Backend,
    error: Option<String>,
}

pub struct Connection {
    config: PathBuf,
    inner: Mutex<Inner>,
}

pub enum Event {
    Changed,
    Status(Status),
}

impl Connection {
    pub fn load(config_dir: &Path) -> Connection {
        let config = config_dir.join("server.json");
        let backend = match std::fs::read_to_string(&config) {
            Err(e) if e.kind() == std::io::ErrorKind::NotFound => Backend::Local,
            Err(e) => Backend::Broken {
                url: None,
                reason: format!("couldn’t read the server settings ({e})"),
            },
            Ok(text) => open_saved(&text),
        };
        Connection {
            config,
            inner: Mutex::new(Inner {
                backend,
                error: None,
            }),
        }
    }

    fn lock(&self) -> MutexGuard<'_, Inner> {
        self.inner.lock().unwrap_or_else(|e| e.into_inner())
    }

    /// Palvelimen asiakas, `None` paikallisessa tilassa.
    pub fn remote(&self) -> Result<Option<Arc<Client>>, String> {
        match &self.lock().backend {
            Backend::Local => Ok(None),
            Backend::Server(client) => Ok(Some(client.clone())),
            Backend::Broken { reason, .. } => Err(format!("{OFFLINE}{reason}")),
        }
    }

    pub fn is_local(&self) -> bool {
        matches!(self.lock().backend, Backend::Local)
    }

    pub fn status(&self) -> Status {
        let inner = self.lock();
        match &inner.backend {
            Backend::Local => Status {
                mode: "local",
                url: None,
                error: None,
            },
            Backend::Server(client) => Status {
                mode: "server",
                url: Some(client.url().as_str().to_string()),
                error: inner.error.clone(),
            },
            Backend::Broken { url, reason } => Status {
                mode: "server",
                url: url.clone(),
                error: Some(format!("{OFFLINE}{reason}")),
            },
        }
    }

    pub fn test(&self, url: &str, key: &str) -> Result<(Client, String), String> {
        let url = ServerUrl::parse(url)?;
        // Tallennettu avain haetaan osoitteen mukaan, joten se ei voi mennä toiselle palvelimelle.
        let key = match key.trim() {
            "" => read_key(url.as_str())?,
            key => key.to_string(),
        };
        let client = Client::new(url, &key)?;
        client.revision()?;
        Ok((client, key))
    }

    pub fn use_server(&self, url: &str, key: &str) -> Result<Status, String> {
        let (client, key) = self.test(url, key)?;
        let url = client.url().as_str().to_string();
        let previous = self.status().url;
        entry(&url)?
            .set_password(&key)
            .map_err(|e| format!("Couldn’t save the key to the keychain: {e}"))?;
        self.write_config(&url)
            .map_err(|e| format!("Couldn’t save the server settings: {e}"))?;
        *self.lock() = Inner {
            backend: Backend::Server(Arc::new(client)),
            error: None,
        };
        if let Some(old) = previous.filter(|old| *old != url) {
            let _ = delete_key(&old);
        }
        Ok(self.status())
    }

    pub fn use_local(&self) -> Result<Status, String> {
        let previous = self.status().url;
        match std::fs::remove_file(&self.config) {
            Err(e) if e.kind() != std::io::ErrorKind::NotFound => {
                return Err(format!("Couldn’t remove the server settings: {e}"));
            }
            _ => {}
        }
        *self.lock() = Inner {
            backend: Backend::Local,
            error: None,
        };
        let mut status = self.status();
        if let Some(Err(e)) = previous.map(|url| delete_key(&url)) {
            status.error = Some(format!("Couldn’t remove the key from the keychain: {e}"));
        }
        Ok(status)
    }

    fn write_config(&self, url: &str) -> std::io::Result<()> {
        if let Some(dir) = self.config.parent() {
            std::fs::create_dir_all(dir)?;
        }
        let partial = self.config.with_extension("json.partial");
        std::fs::write(&partial, json!({ "url": url }).to_string())?;
        std::fs::rename(&partial, &self.config)
    }

    /// Kirjaa vahdin havainnon, jos palvelin on yhä sama. Palauttaa tilan, jos se muuttui.
    fn note(&self, client: &Arc<Client>, error: Option<String>) -> Option<Status> {
        let mut inner = self.lock();
        let current = matches!(&inner.backend, Backend::Server(c) if Arc::ptr_eq(c, client));
        if !current || inner.error == error {
            return None;
        }
        inner.error = error;
        drop(inner);
        Some(self.status())
    }
}

fn open_saved(text: &str) -> Backend {
    let saved = serde_json::from_str::<Value>(text)
        .ok()
        .and_then(|v| v["url"].as_str().map(str::to_string));
    let Some(text) = saved else {
        return Backend::Broken {
            url: None,
            reason: "the server settings are damaged".into(),
        };
    };
    let client = ServerUrl::parse(&text)
        .and_then(|url| read_key(url.as_str()).and_then(|key| Client::new(url, &key)));
    match client {
        Ok(client) => Backend::Server(Arc::new(client)),
        Err(reason) => Backend::Broken {
            url: Some(text),
            reason,
        },
    }
}

fn entry(url: &str) -> Result<keyring::Entry, String> {
    keyring::Entry::new(KEYRING_SERVICE, url)
        .map_err(|e| format!("The keychain isn’t available: {e}"))
}

fn read_key(url: &str) -> Result<String, String> {
    entry(url)?.get_password().map_err(|e| match e {
        keyring::Error::NoEntry => "enter the server key".to_string(),
        e => format!("couldn’t read the key from the keychain: {e}"),
    })
}

fn delete_key(url: &str) -> Result<(), String> {
    match entry(url)?.delete_credential() {
        Ok(()) | Err(keyring::Error::NoEntry) => Ok(()),
        Err(e) => Err(e.to_string()),
    }
}

/// Kysyy palvelimen muutoslaskuria omassa säikeessään. Paikallisessa tilassa ei tee mitään.
pub fn watch(connection: Arc<Connection>, on_event: impl Fn(Event) + Send + 'static) {
    std::thread::spawn(move || {
        let mut last: Option<(Arc<Client>, u64)> = None;
        loop {
            let Ok(Some(client)) = connection.remote() else {
                last = None;
                std::thread::sleep(POLL);
                continue;
            };
            let result = client.revision();
            let status = connection.note(&client, result.as_ref().err().cloned());
            if let Some(status) = status {
                on_event(Event::Status(status));
            }
            if let Ok(revision) = result {
                let changed = match &last {
                    Some((c, seen)) => Arc::ptr_eq(c, &client) && *seen != revision,
                    None => false,
                };
                if changed {
                    on_event(Event::Changed);
                }
                last = Some((client, revision));
                std::thread::sleep(POLL);
            } else {
                std::thread::sleep(POLL_OFFLINE);
            }
        }
    });
}
