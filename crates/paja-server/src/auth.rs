//! Avaimen tarkistus ja väärien avainten rajoitus.

use std::collections::HashMap;
use std::net::IpAddr;
use std::path::Path;
use std::sync::Mutex;
use std::time::{Duration, Instant};

use sha2::{Digest, Sha256};
use subtle::ConstantTimeEq;

/// Lyhin hyväksytty avain. `openssl rand -hex 32` tuottaa 64 merkkiä.
pub const MIN_KEY_LEN: usize = 32;

/// Palvelimen avain. Muistissa pidetään vain tiiviste, eikä avainta voi tulostaa.
pub struct Key([u8; 32]);

impl Key {
    pub fn new(text: &str) -> Result<Key, String> {
        let text = text.trim();
        if text.len() < MIN_KEY_LEN {
            return Err(format!(
                "avain on liian lyhyt (vähintään {MIN_KEY_LEN} merkkiä). Luo avain: openssl rand -hex 32"
            ));
        }
        if !text.bytes().all(|b| b.is_ascii_graphic()) {
            return Err("avaimessa saa olla vain ASCII-merkkejä ilman välilyöntejä".into());
        }
        Ok(Key(Sha256::digest(text).into()))
    }

    /// Lukee avaimen muuttujasta `PAJA_KEY` tai tiedostosta `PAJA_KEY_FILE`.
    pub fn from_env() -> Result<Key, String> {
        let var = |name| std::env::var(name).ok().filter(|v| !v.trim().is_empty());
        match (var("PAJA_KEY"), var("PAJA_KEY_FILE")) {
            (Some(_), Some(_)) => Err("aseta vain toinen: PAJA_KEY tai PAJA_KEY_FILE".into()),
            (Some(key), None) => Key::new(&key),
            (None, Some(path)) => Key::from_file(Path::new(&path)),
            (None, None) => Err("avain puuttuu: aseta PAJA_KEY_FILE tai PAJA_KEY".into()),
        }
    }

    fn from_file(path: &Path) -> Result<Key, String> {
        let text = std::fs::read_to_string(path)
            .map_err(|e| format!("avaintiedostoa {} ei voi lukea: {e}", path.display()))?;
        Key::new(&text)
    }

    /// Vertaa `Authorization`-otsikon arvoa vakioajassa. Tiivisteet ovat aina yhtä pitkiä,
    /// joten vertailu ei paljasta myöskään avaimen pituutta.
    pub fn accepts(&self, authorization: Option<&str>) -> bool {
        let Some((scheme, token)) = authorization.and_then(|v| v.split_once(' ')) else {
            return false;
        };
        scheme.eq_ignore_ascii_case("bearer") && self.matches(token)
    }

    /// Kirjautumissivulle liitetty avain.
    pub fn matches(&self, text: &str) -> bool {
        let given: [u8; 32] = Sha256::digest(text.trim()).into();
        given.ct_eq(&self.0).into()
    }

    /// Istuntotunnuksen tiiviste. Avain on mukana, joten avaimen vaihto mitätöi kaikki istunnot.
    pub fn session_hash(&self, token: &str) -> String {
        let hash = Sha256::new().chain_update(self.0).chain_update(token);
        crate::sessions::hex(&hash.finalize())
    }
}

/// Väärien avainten laskuri osoitteittain. Oikea avain menee aina läpi: muuten kuka tahansa
/// samasta osoitteesta (esim. claude.ai:n yhteiset osoitteet) voisi lukita omistajan ulos.
pub struct Failures {
    max: u32,
    window: Duration,
    seen: Mutex<HashMap<IpAddr, (Instant, u32)>>,
}

const MAX_TRACKED: usize = 10_000;

impl Failures {
    pub fn new(max: u32, window: Duration) -> Failures {
        Failures {
            max,
            window,
            seen: Mutex::new(HashMap::new()),
        }
    }

    /// Kirjaa väärän avaimen. Palauttaa yritysten määrän tässä jaksossa.
    pub fn record(&self, ip: IpAddr) -> u32 {
        let now = Instant::now();
        let mut seen = self.seen.lock().unwrap_or_else(|e| e.into_inner());
        if seen.len() >= MAX_TRACKED && !seen.contains_key(&ip) {
            seen.retain(|_, (start, _)| now.duration_since(*start) < self.window);
            if seen.len() >= MAX_TRACKED {
                return self.max + 1;
            }
        }
        let entry = seen.entry(ip).or_insert((now, 0));
        if now.duration_since(entry.0) >= self.window {
            *entry = (now, 0);
        }
        entry.1 = entry.1.saturating_add(1);
        entry.1
    }

    pub fn max(&self) -> u32 {
        self.max
    }

    pub fn window(&self) -> Duration {
        self.window
    }
}

#[cfg(test)]
mod tests {
    use super::*;

    const KEY: &str = "0123456789abcdef0123456789abcdef";

    #[test]
    fn short_or_odd_keys_are_rejected() {
        assert!(Key::new("").is_err());
        assert!(Key::new(&KEY[1..]).is_err());
        assert!(Key::new(&format!("{KEY} {KEY}")).is_err());
        assert!(Key::new(&format!("{KEY}\n")).is_ok());
    }

    #[test]
    fn only_the_exact_bearer_key_is_accepted() {
        let key = Key::new(KEY).unwrap();
        assert!(key.accepts(Some(&format!("Bearer {KEY}"))));
        assert!(key.accepts(Some(&format!("bearer {KEY}"))));
        assert!(!key.accepts(None));
        assert!(!key.accepts(Some(KEY)));
        assert!(!key.accepts(Some("Bearer ")));
        assert!(!key.accepts(Some(&format!("Basic {KEY}"))));
        assert!(!key.accepts(Some(&format!("Bearer {KEY}0"))));
    }

    #[test]
    fn failures_are_counted_per_address_and_expire() {
        let failures = Failures::new(2, Duration::from_millis(40));
        let a: IpAddr = "192.0.2.1".parse().unwrap();
        let b: IpAddr = "192.0.2.2".parse().unwrap();
        assert_eq!((failures.record(a), failures.record(a)), (1, 2));
        assert_eq!(failures.record(b), 1);
        std::thread::sleep(Duration::from_millis(50));
        assert_eq!(failures.record(a), 1);
    }
}
