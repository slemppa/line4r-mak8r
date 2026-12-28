//! Selaimen istunnot. Selain saa satunnaisen tunnuksen, levylle menee vain sen tiiviste.

use std::collections::HashMap;
use std::io::Write;
use std::path::{Path, PathBuf};
use std::sync::Mutex;
use std::time::{Duration, SystemTime, UNIX_EPOCH};

use rand::{rngs::OsRng, RngCore};

/// `__Host-`: selain hyväksyy evästeen vain tältä osoitteelta, ei esim. rinnakkaisilta alidomaineilta.
pub const COOKIE: &str = "__Host-paja";
const MAX_SESSIONS: usize = 50;

pub struct Sessions {
    file: PathBuf,
    ttl: Duration,
    /// Tunnuksen tiiviste → vanhenemishetki (Unix-sekunteja).
    active: Mutex<HashMap<String, u64>>,
}

impl Sessions {
    pub fn open(file: PathBuf, ttl: Duration) -> Result<Sessions, String> {
        let active = match std::fs::read_to_string(&file) {
            // Rikkinäinen tiedosto ei saa estää käynnistystä: silloin kirjaudutaan uudelleen.
            Ok(text) => serde_json::from_str(&text).unwrap_or_default(),
            Err(e) if e.kind() == std::io::ErrorKind::NotFound => HashMap::new(),
            Err(e) => return Err(format!("istuntoja {} ei voi lukea: {e}", file.display())),
        };
        Ok(Sessions {
            file,
            ttl,
            active: Mutex::new(active),
        })
    }

    /// `hash` laskee tunnuksen tiivisteen avaimen kanssa, joten avaimen vaihto mitätöi istunnot.
    pub fn create(&self, hash: impl Fn(&str) -> String) -> std::io::Result<String> {
        let token = random_hex::<32>();
        let now = now();
        let mut active = self.lock();
        active.retain(|_, expires| *expires > now);
        while active.len() >= MAX_SESSIONS {
            let oldest = active
                .iter()
                .min_by_key(|(_, e)| **e)
                .map(|(h, _)| h.clone());
            oldest.map(|h| active.remove(&h));
        }
        active.insert(hash(&token), now + self.ttl.as_secs());
        write(&self.file, &active)?;
        Ok(token)
    }

    pub fn is_valid(&self, hash: &str) -> bool {
        self.lock().get(hash).is_some_and(|e| *e > now())
    }

    pub fn remove(&self, hash: &str) -> std::io::Result<()> {
        let mut active = self.lock();
        match active.remove(hash) {
            Some(_) => write(&self.file, &active),
            None => Ok(()),
        }
    }

    pub fn cookie(&self, token: &str) -> String {
        cookie(token, self.ttl.as_secs())
    }

    fn lock(&self) -> std::sync::MutexGuard<'_, HashMap<String, u64>> {
        self.active.lock().unwrap_or_else(|e| e.into_inner())
    }
}

pub fn expired_cookie() -> String {
    cookie("", 0)
}

fn cookie(value: &str, max_age: u64) -> String {
    format!("{COOKIE}={value}; Max-Age={max_age}; Path=/; HttpOnly; Secure; SameSite=Strict")
}

fn now() -> u64 {
    SystemTime::now()
        .duration_since(UNIX_EPOCH)
        .map_or(0, |d| d.as_secs())
}

/// Kirjoittaa ensin viereen, jotta keskeytys ei riko tiedostoa.
fn write(file: &Path, active: &HashMap<String, u64>) -> std::io::Result<()> {
    let temp = file.with_extension("tmp");
    let mut options = std::fs::OpenOptions::new();
    options.write(true).create(true).truncate(true);
    #[cfg(unix)]
    std::os::unix::fs::OpenOptionsExt::mode(&mut options, 0o600);
    let mut out = options.open(&temp)?;
    out.write_all(serde_json::to_string(active)?.as_bytes())?;
    out.sync_all()?;
    drop(out);
    std::fs::rename(&temp, file)
}

pub fn random_hex<const N: usize>() -> String {
    let mut bytes = [0u8; N];
    OsRng.fill_bytes(&mut bytes);
    hex(&bytes)
}

pub fn hex(bytes: &[u8]) -> String {
    bytes.iter().map(|b| format!("{b:02x}")).collect()
}
