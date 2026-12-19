use std::path::{Path, PathBuf};
use std::sync::atomic::{AtomicBool, Ordering};
use std::sync::Arc;
use std::thread::JoinHandle;
use std::time::Duration;

use rusqlite::{Connection, OpenFlags};

/// Kuuntelee tietokannan muutoksia, jotka mikä tahansa yhteys (sovellus itse tai `paja-mcp`)
/// on tehnyt.
///
/// Swift-versio käytti Darwin-notifikaatioita, joita ei ole Windowsilla. Tässä pollataan omalla
/// yhteydellä `PRAGMA data_version` -arvoa, joka muuttuu aina, kun jokin *muu* yhteys on
/// kirjoittanut tietokantaan. Koska vahdilla on oma yhteytensä, myös sovelluksen omat
/// kirjoitukset näkyvät muutoksina. Polku toimii kaikilla alustoilla.
pub struct ChangeWatcher {
    stop: Arc<AtomicBool>,
    handle: Option<JoinHandle<()>>,
}

impl ChangeWatcher {
    /// Käynnistää vahdin. `on_change` kutsutaan vahdin omalla säikeellä enintään kerran per jakso.
    pub fn start(
        path: impl AsRef<Path>,
        interval: Duration,
        on_change: impl Fn() + Send + 'static,
    ) -> ChangeWatcher {
        let path: PathBuf = path.as_ref().to_path_buf();
        let stop = Arc::new(AtomicBool::new(false));
        let flag = stop.clone();
        let handle = std::thread::Builder::new()
            .name("paja-watcher".into())
            .spawn(move || {
                let mut conn: Option<Connection> = None;
                let mut last: Option<i64> = None;
                while !flag.load(Ordering::Relaxed) {
                    if conn.is_none() {
                        conn = open(&path);
                    }
                    let version = conn.as_ref().and_then(data_version);
                    match version {
                        Some(v) => {
                            if last.is_some_and(|l| l != v) {
                                on_change();
                            }
                            last = Some(v);
                        }
                        None => conn = None,
                    }
                    std::thread::sleep(interval);
                }
            })
            .expect("vahtisäikeen käynnistys");
        ChangeWatcher {
            stop,
            handle: Some(handle),
        }
    }

    /// Lopettaa kuuntelun ja odottaa säikeen päättymistä.
    pub fn stop(&mut self) {
        self.stop.store(true, Ordering::Relaxed);
        if let Some(handle) = self.handle.take() {
            let _ = handle.join();
        }
    }
}

impl Drop for ChangeWatcher {
    fn drop(&mut self) {
        self.stop();
    }
}

fn open(path: &Path) -> Option<Connection> {
    let conn = Connection::open_with_flags(
        path,
        OpenFlags::SQLITE_OPEN_READ_WRITE
            | OpenFlags::SQLITE_OPEN_NO_MUTEX
            | OpenFlags::SQLITE_OPEN_URI,
    )
    .ok()?;
    conn.busy_timeout(Duration::from_millis(1000)).ok()?;
    Some(conn)
}

fn data_version(conn: &Connection) -> Option<i64> {
    conn.query_row("PRAGMA data_version", [], |r| r.get(0)).ok()
}
