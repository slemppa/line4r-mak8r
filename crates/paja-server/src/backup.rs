//! Tietokannan varmuuskopio SQLiten omalla backup-rajapinnalla. Kopio on ehjä, vaikka palvelin
//! kirjoittaisi samaan aikaan; pelkkä tiedoston kopiointi jättäisi WAL-tiedoston sisällön pois.

use std::path::{Path, PathBuf};
use std::time::Duration;

use rusqlite::{backup::Backup, Connection, OpenFlags};

const PREFIX: &str = "paja-";
const SUFFIX: &str = ".sqlite";

/// Kopioi kannan kansioon nimellä `paja-<leima>.sqlite`, tarkistaa kopion ja poistaa vanhimmat
/// niin, että `keep` uusinta jää. Vanhoihin kosketaan vasta, kun uusi kopio on ehjä.
pub fn run(db: &Path, dir: &Path, stamp: &str, keep: usize) -> Result<PathBuf, String> {
    std::fs::create_dir_all(dir).map_err(|e| format!("{}: {e}", dir.display()))?;
    let target = dir.join(format!("{PREFIX}{stamp}{SUFFIX}"));
    let partial = dir.join(format!("{PREFIX}{stamp}.partial"));
    let _ = std::fs::remove_file(&partial);
    copy(db, &partial).map_err(|e| {
        let _ = std::fs::remove_file(&partial);
        format!("varmuuskopio epäonnistui: {e}")
    })?;
    std::fs::rename(&partial, &target).map_err(|e| format!("{}: {e}", target.display()))?;
    prune(dir, keep).map_err(|e| format!("vanhojen kopioiden poisto: {e}"))?;
    Ok(target)
}

fn copy(db: &Path, target: &Path) -> Result<(), String> {
    let text = |e: rusqlite::Error| e.to_string();
    let flags = OpenFlags::SQLITE_OPEN_READ_WRITE | OpenFlags::SQLITE_OPEN_NO_MUTEX;
    let source = Connection::open_with_flags(db, flags).map_err(text)?;
    source.busy_timeout(Duration::from_secs(10)).map_err(text)?;
    let mut copy = Connection::open(target).map_err(text)?;
    Backup::new(&source, &mut copy)
        .and_then(|b| b.run_to_completion(1000, Duration::from_millis(20), None))
        .map_err(text)?;
    // Kopio yhdeksi tiedostoksi: ilman tätä avaaminen loisi viereen -wal- ja -shm-tiedostot.
    copy.query_row("PRAGMA journal_mode=DELETE", [], |_| Ok(()))
        .map_err(text)?;
    let check: String = copy
        .query_row("PRAGMA integrity_check", [], |r| r.get(0))
        .map_err(text)?;
    if check != "ok" {
        return Err(format!("kopion tarkistus: {check}"));
    }
    Ok(())
}

fn prune(dir: &Path, keep: usize) -> std::io::Result<()> {
    let mut copies: Vec<PathBuf> = std::fs::read_dir(dir)?
        .filter_map(|e| e.ok().map(|e| e.path()))
        .filter(|p| {
            p.file_name()
                .and_then(|n| n.to_str())
                .is_some_and(|n| n.starts_with(PREFIX) && n.ends_with(SUFFIX))
        })
        .collect();
    copies.sort();
    for old in copies.iter().rev().skip(keep.max(1)) {
        std::fs::remove_file(old)?;
    }
    Ok(())
}

#[cfg(test)]
mod tests {
    use super::*;
    use paja_core::{Actor, Store};

    #[test]
    fn copies_a_live_database_and_keeps_the_newest() {
        let dir = tempfile::tempdir().unwrap();
        let db = dir.path().join("paja.sqlite");
        let backups = dir.path().join("kopiot");
        let store = Store::open(&db).unwrap(); // yhteys pysyy auki, data on vielä WALissa
        store
            .create_area("Testi", "TST", "", "", Actor::Sami)
            .unwrap();

        for day in ["20260101", "20260102", "20260103"] {
            run(&db, &backups, day, 2).unwrap();
        }
        let mut names: Vec<_> = std::fs::read_dir(&backups)
            .unwrap()
            .map(|e| e.unwrap().file_name().into_string().unwrap())
            .collect();
        names.sort();
        assert_eq!(names, ["paja-20260102.sqlite", "paja-20260103.sqlite"]);

        let restored = Store::open(backups.join("paja-20260103.sqlite")).unwrap();
        assert_eq!(restored.sidebar().unwrap().areas[0].key, "TST");
    }

    #[test]
    fn missing_database_is_an_error_and_leaves_nothing_behind() {
        let dir = tempfile::tempdir().unwrap();
        let backups = dir.path().join("kopiot");
        assert!(run(&dir.path().join("ei-ole.sqlite"), &backups, "x", 2).is_err());
        assert_eq!(std::fs::read_dir(&backups).unwrap().count(), 0);
    }
}
