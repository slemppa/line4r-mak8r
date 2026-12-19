use std::path::{Path, PathBuf};
use std::sync::{Mutex, MutexGuard};
use std::time::Duration;

use chrono::{DateTime, Local, NaiveDate, Utc};
use rand::RngCore;
use rusqlite::{params, Connection, OptionalExtension, Params, Row, TransactionBehavior};

use crate::models::{Actor, Result, StoreError};
use crate::schema;

/// Pääsy Paja-tietokantaan. Yksi yhteys per Store; kaikki käyttö sarjoitetaan lukolla,
/// joten Storea voi kutsua mistä tahansa säikeestä.
///
/// Toisin kuin Swift-versiossa, transaktiot eivät ole sisäkkäisiä: julkiset metodit avaavat
/// oman transaktionsa ja sisäiset apurit saavat valmiin yhteyden (`&Connection`).
pub struct Store {
    path: String,
    conn: Mutex<Connection>,
}

impl Store {
    /// Avaa (ja tarvittaessa luo) tietokannan ja ajaa puuttuvat migraatiot.
    pub fn open(path: impl AsRef<Path>) -> Result<Store> {
        let path = path.as_ref();
        let text = path.to_string_lossy().to_string();
        if text != ":memory:" && !text.starts_with("file:") {
            if let Some(dir) = path.parent().filter(|d| !d.as_os_str().is_empty()) {
                std::fs::create_dir_all(dir).map_err(|e| {
                    StoreError::Io(format!("Couldn’t create {}: {e}", dir.display()))
                })?;
            }
        }
        let mut conn = Connection::open(path)?;
        configure(&conn)?;
        schema::migrate(&mut conn)?;
        Ok(Store {
            path: text,
            conn: Mutex::new(conn),
        })
    }

    pub fn path(&self) -> &str {
        &self.path
    }

    /// Oletuspolku: käyttäjän datahakemisto / `Paja/paja.sqlite`.
    /// macOS: `~/Library/Application Support/Paja/paja.sqlite` (sama kuin Swift-versiossa),
    /// Windows: `%APPDATA%\Paja\paja.sqlite`, Linux: `~/.local/share/Paja/paja.sqlite`.
    pub fn default_path() -> PathBuf {
        data_dir().join("Paja").join("paja.sqlite")
    }

    /// Tietokannan polku: `PAJA_DB`, jos asetettu (kehitys ja testit), muuten oletuspolku.
    pub fn path_from_env() -> PathBuf {
        match std::env::var("PAJA_DB") {
            Ok(p) if !p.trim().is_empty() => expand_tilde(p.trim()),
            _ => Self::default_path(),
        }
    }

    /// Ajaa `body`:n `BEGIN IMMEDIATE … COMMIT` -transaktiossa. Virhe peruu transaktion.
    pub fn write<T>(&self, body: impl FnOnce(&Connection) -> Result<T>) -> Result<T> {
        let mut conn = self.lock();
        let tx = conn.transaction_with_behavior(TransactionBehavior::Immediate)?;
        let value = body(&tx)?;
        tx.commit()?;
        Ok(value)
    }

    /// Ajaa `body`:n lukutransaktiossa, joten se näkee yhtenäisen tilannekuvan.
    pub fn read<T>(&self, body: impl FnOnce(&Connection) -> Result<T>) -> Result<T> {
        let mut conn = self.lock();
        let tx = conn.transaction_with_behavior(TransactionBehavior::Deferred)?;
        let value = body(&tx)?;
        tx.commit()?;
        Ok(value)
    }

    fn lock(&self) -> MutexGuard<'_, Connection> {
        self.conn.lock().unwrap_or_else(|e| e.into_inner())
    }
}

pub(crate) fn configure(conn: &Connection) -> rusqlite::Result<()> {
    conn.busy_timeout(Duration::from_millis(5000))?;
    conn.query_row("PRAGMA journal_mode=WAL", [], |_| Ok(()))?;
    conn.execute_batch("PRAGMA foreign_keys=ON; PRAGMA synchronous=NORMAL;")
}

pub(crate) fn data_dir() -> PathBuf {
    dirs::data_dir()
        .or_else(|| dirs::home_dir().map(|h| h.join(".local").join("share")))
        .unwrap_or_else(|| PathBuf::from("."))
}

fn expand_tilde(path: &str) -> PathBuf {
    if let Some(rest) = path.strip_prefix("~/").or_else(|| path.strip_prefix("~\\")) {
        if let Some(home) = dirs::home_dir() {
            return home.join(rest);
        }
    }
    PathBuf::from(path)
}

// MARK: - Tunnisteet ja ajat

/// Uusi tunniste: 16 heksamerkkiä.
pub fn new_id() -> String {
    let mut bytes = [0u8; 8];
    rand::thread_rng().fill_bytes(&mut bytes);
    bytes.iter().map(|b| format!("{b:02x}")).collect()
}

/// Nykyhetki ISO8601-tekstinä millisekunteineen (esim. `2026-11-09T10:15:30.123Z`).
pub fn now_iso() -> String {
    iso_string(Utc::now())
}

pub(crate) fn iso_string(date: DateTime<Utc>) -> String {
    date.format("%Y-%m-%dT%H:%M:%S%.3fZ").to_string()
}

/// Tämä päivä paikallisessa aikavyöhykkeessä.
pub(crate) fn today() -> NaiveDate {
    Local::now().date_naive()
}

pub(crate) fn day_string(date: NaiveDate) -> String {
    date.format("%Y-%m-%d").to_string()
}

// MARK: - Kyselyapurit

pub(crate) fn query<T, P: Params>(
    db: &Connection,
    sql: &str,
    args: P,
    map: impl FnMut(&Row) -> rusqlite::Result<T>,
) -> Result<Vec<T>> {
    let mut stmt = db.prepare(sql)?;
    let rows = stmt.query_map(args, map)?;
    Ok(rows.collect::<rusqlite::Result<Vec<T>>>()?)
}

pub(crate) fn query_one<T, P: Params>(
    db: &Connection,
    sql: &str,
    args: P,
    map: impl FnOnce(&Row) -> rusqlite::Result<T>,
) -> Result<Option<T>> {
    Ok(db.query_row(sql, args, map).optional()?)
}

pub(crate) fn exists<P: Params>(db: &Connection, sql: &str, args: P) -> Result<bool> {
    Ok(query_one(db, sql, args, |_| Ok(()))?.is_some())
}

pub(crate) fn count<P: Params>(db: &Connection, sql: &str, args: P) -> Result<i64> {
    Ok(query_one(db, sql, args, |r| r.get::<_, i64>(0))?.unwrap_or(0))
}

/// `?, ?, ?` -lista `IN`-lauseeseen.
pub(crate) fn placeholders(n: usize) -> String {
    vec!["?"; n].join(", ")
}

/// Kirjaa aktiviteettirivin. Kutsutaan kirjoitustransaktion sisältä.
pub(crate) fn log_activity(
    db: &Connection,
    actor: Actor,
    entity_type: &str,
    entity_id: &str,
    summary: &str,
) -> Result<()> {
    db.execute(
        "INSERT INTO activity (id, actor, entityType, entityId, summary, createdAt) VALUES (?, ?, ?, ?, ?, ?)",
        params![new_id(), actor.as_str(), entity_type, entity_id, summary, now_iso()],
    )?;
    Ok(())
}
