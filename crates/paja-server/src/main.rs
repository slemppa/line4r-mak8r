//! paja-server: käynnistys ympäristömuuttujista. Asetukset kuvataan tiedostossa `deploy/README.md`.
//!
//! `paja-server` käynnistää palvelimen, `paja-server backup <kansio>` ottaa varmuuskopion.

use std::path::{Path, PathBuf};
use std::process::ExitCode;

use chrono::{Local, Offset, TimeZone};
use paja_server::{auth::Key, backup, web::Web, Options, Server};

const DEFAULT_TZ: &str = "Europe/Helsinki";

fn main() -> ExitCode {
    // Ennen säikeitä: ydin laskee "tänään"-päivän paikallisesta ajasta.
    std::env::set_var("TZ", DEFAULT_TZ);
    let args: Vec<String> = std::env::args().skip(1).collect();
    let args: Vec<&str> = args.iter().map(String::as_str).collect();
    let result = match args.as_slice() {
        [] => serve(),
        ["backup", dir] => run_backup(Path::new(dir)),
        _ => Err("käyttö: paja-server [backup <kansio>]".into()),
    };
    match result {
        Ok(()) => ExitCode::SUCCESS,
        Err(message) => {
            eprintln!("paja-server: {message}");
            ExitCode::FAILURE
        }
    }
}

fn var(name: &str) -> Option<String> {
    std::env::var(name).ok().filter(|v| !v.trim().is_empty())
}

/// Kannan polku pitää antaa itse, jotta palvelin ei avaa vahingossa sovelluksen omaa kantaa.
fn db_path() -> Result<PathBuf, String> {
    var("PAJA_DB")
        .map(PathBuf::from)
        .ok_or_else(|| "tietokannan polku puuttuu: aseta PAJA_DB".into())
}

/// Jos aikavyöhyketiedot puuttuvat koneelta, `Local` käyttää hiljaa UTC:tä. Silloin päivä
/// vaihtuisi väärään aikaan, joten palvelin ei käynnisty.
fn check_time_zone() -> Result<(), String> {
    let hours = |month| {
        let noon = chrono::Utc
            .with_ymd_and_hms(2026, month, 1, 12, 0, 0)
            .unwrap();
        noon.with_timezone(&Local).offset().fix().local_minus_utc() / 3600
    };
    if (hours(1), hours(7)) == (2, 3) {
        Ok(())
    } else {
        Err(format!("aikavyöhyke {DEFAULT_TZ} puuttuu (asenna tzdata)"))
    }
}

fn run_backup(dir: &Path) -> Result<(), String> {
    check_time_zone()?;
    let keep = match var("PAJA_BACKUP_KEEP") {
        Some(n) => n.parse().map_err(|_| "PAJA_BACKUP_KEEP ei ole luku")?,
        None => 30,
    };
    let stamp = Local::now().format("%Y%m%d-%H%M%S").to_string();
    let file = backup::run(&db_path()?, dir, &stamp, keep)?;
    println!("paja-server: varmuuskopio {}", file.display());
    Ok(())
}

fn serve() -> Result<(), String> {
    check_time_zone()?;
    let mut options = Options::new(Key::from_env()?);
    options.trust_proxy = var("PAJA_TRUST_PROXY").as_deref() == Some("1");
    options.allowed_origins = var("PAJA_ALLOWED_ORIGINS")
        .unwrap_or_default()
        .split(',')
        .map(|o| o.trim().to_string())
        .filter(|o| !o.is_empty())
        .collect();
    options.web = match var("PAJA_WEB") {
        Some(dir) => Some(Web::load(Path::new(&dir))?),
        None => None,
    };
    let db = db_path()?;
    let address = var("PAJA_LISTEN").unwrap_or_else(|| "127.0.0.1:8421".into());
    let server = Server::open(&db, options)?;

    let runtime = tokio::runtime::Runtime::new().map_err(|e| e.to_string())?;
    runtime.block_on(async {
        let listener = tokio::net::TcpListener::bind(&address)
            .await
            .map_err(|e| format!("osoite {address} ei käy: {e}"))?;
        eprintln!("paja-server: http://{address} ({})", db.display());
        server.serve(listener, stop_signal()).await;
        Ok(())
    })
}

async fn stop_signal() {
    #[cfg(unix)]
    {
        use tokio::signal::unix::{signal, SignalKind};
        if let Ok(mut terminate) = signal(SignalKind::terminate()) {
            tokio::select! {
                _ = terminate.recv() => {}
                _ = tokio::signal::ctrl_c() => {}
            }
            return;
        }
    }
    let _ = tokio::signal::ctrl_c().await;
}
