//! PAJA_TZ oikealla ohjelmalla: varmuuskopion nimessä on paikallinen aika, joten se paljastaa vyöhykkeen.
#![cfg(unix)]

use std::process::{Command, Output};

use chrono::{Duration, NaiveDateTime, Utc};

/// Ajaa varmuuskopion annetulla vyöhykkeellä. Kannan polku on `dir`-kansiossa.
fn backup(dir: &std::path::Path, zone: Option<&str>) -> Output {
    let db = dir.join("paja.sqlite");
    paja_core::Store::open(&db).unwrap();
    let mut command = Command::new(env!("CARGO_BIN_EXE_paja-server"));
    command
        .args(["backup", dir.join("kopiot").to_str().unwrap()])
        .env("PAJA_DB", &db)
        .env("TZ", "America/New_York") // koneen oma asetus ei saa vaikuttaa
        .env_remove("PAJA_TZ")
        .env_remove("PAJA_BACKUP_KEEP");
    if let Some(zone) = zone {
        command.env("PAJA_TZ", zone);
    }
    command.output().unwrap()
}

/// Varmuuskopion nimen ero UTC-aikaan minuutteina, pyöristettynä lähimpään varttiin.
fn offset_minutes(zone: Option<&str>) -> i64 {
    let dir = tempfile::tempdir().unwrap();
    let output = backup(dir.path(), zone);
    let error = String::from_utf8_lossy(&output.stderr);
    assert!(output.status.success(), "{zone:?}: {error}");
    let file = std::fs::read_dir(dir.path().join("kopiot"))
        .unwrap()
        .next()
        .unwrap()
        .unwrap();
    let name = file.file_name().into_string().unwrap();
    let local = NaiveDateTime::parse_from_str(&name, "paja-%Y%m%d-%H%M%S.sqlite").unwrap();
    let minutes = (local - Utc::now().naive_utc() + Duration::seconds(450)).num_seconds();
    minutes.div_euclid(900) * 15
}

#[test]
fn time_zone_comes_from_paja_tz() {
    assert_eq!(offset_minutes(Some("UTC")), 0);
    assert_eq!(offset_minutes(Some("Asia/Tokyo")), 9 * 60);
    assert_eq!(offset_minutes(Some("Asia/Kathmandu")), 5 * 60 + 45);
    assert_eq!(offset_minutes(Some("Etc/GMT+5")), -5 * 60);
}

#[test]
fn default_is_helsinki() {
    for zone in [None, Some(""), Some("Europe/Helsinki")] {
        assert!([120, 180].contains(&offset_minutes(zone)), "{zone:?}");
    }
}

#[test]
fn unknown_time_zone_is_an_error() {
    for zone in [
        "Europe/Helsinky",
        "EET-2EEST",
        "localtime",
        "Europe",
        "../zoneinfo/UTC",
        "/usr/share/zoneinfo/UTC",
        "tzdata.zi",
    ] {
        let dir = tempfile::tempdir().unwrap();
        let output = backup(dir.path(), Some(zone));
        assert!(!output.status.success(), "{zone}");
        let error = String::from_utf8_lossy(&output.stderr);
        assert!(
            error.contains(zone) && error.contains("PAJA_TZ"),
            "{zone}: {error}"
        );
        assert!(!dir.path().join("kopiot").exists(), "{zone}");
    }
}
