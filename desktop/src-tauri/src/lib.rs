//! Paja-työpöytäsovellus: Tauri-ikkuna, joka puhuu suoraan Rust-ytimelle (`paja-api`).
//!
//! Frontti kutsuu yhtä komentoa, `api`, samoilla nimillä ja argumenteilla kuin
//! kehityspalvelin. Tietokannan muutokset (myös `paja-mcp`:n eli Clauden kirjoitukset)
//! välitetään frontille `paja://changed`-tapahtumana.

use std::path::PathBuf;
use std::sync::{Arc, Mutex};
use std::time::Duration;

use paja_core::{ChangeWatcher, LegacyImport, Store};
use serde::Serialize;
use serde_json::Value;
use tauri::{Emitter, Manager, State};

struct AppState {
    store: Arc<Store>,
    native_chrome: bool,
    _watcher: Mutex<Option<ChangeWatcher>>,
}

#[derive(Serialize)]
#[serde(rename_all = "camelCase")]
struct AppInfo {
    db_path: String,
    mcp_path: Option<String>,
    version: String,
    platform: &'static str,
    native_chrome: bool,
}

/// Kaikki frontin data- ja kirjoituskutsut kulkevat tätä kautta (ks. `paja_api::dispatch`).
#[tauri::command(async)]
fn api(state: State<'_, AppState>, cmd: String, args: Option<Value>) -> Result<Value, String> {
    paja_api::dispatch(&state.store, &cmd, args.unwrap_or(Value::Null))
}

#[tauri::command]
fn info(app: tauri::AppHandle, state: State<'_, AppState>) -> AppInfo {
    AppInfo {
        db_path: state.store.path().to_string(),
        mcp_path: mcp_path().map(|p| p.display().to_string()),
        version: app.package_info().version.to_string(),
        platform: std::env::consts::OS,
        native_chrome: state.native_chrome,
    }
}

/// Avaa linkin oletusselaimessa. Vain http(s)- ja mailto-linkit.
#[tauri::command]
fn open_url(url: String) -> Result<(), String> {
    let allowed = ["https://", "http://", "mailto:"];
    if !allowed.iter().any(|p| url.starts_with(p)) {
        return Err(format!("Refusing to open {url}"));
    }
    tauri_plugin_opener::open_url(url, None::<&str>).map_err(|e| e.to_string())
}

/// Sovelluksen mukana tuleva MCP-palvelin (sidecar) on pääohjelman vieressä.
fn mcp_path() -> Option<PathBuf> {
    let exe = std::env::current_exe().ok()?;
    let dir = exe.parent()?;
    let name = if cfg!(windows) {
        "paja-mcp.exe"
    } else {
        "paja-mcp"
    };
    let candidate = dir.join(name);
    candidate.exists().then_some(candidate)
}

/// Asettaa ikkunaefektin. Palauttaa true, jos tausta on läpikuultava (frontti piirtää silloin
/// läpinäkyvän taustan).
fn apply_window_chrome(window: &tauri::WebviewWindow) -> bool {
    #[cfg(target_os = "macos")]
    {
        // Sivupalkin vibrancy tulee tauri.macos.conf.json:sta.
        let _ = window;
        true
    }
    #[cfg(windows)]
    {
        use tauri::utils::config::WindowEffectsConfig;
        use tauri::window::Effect;
        // Mica vaatii Windows 11:n (build 22000+). Windows 10:ssä tausta on läpinäkymätön.
        let build = match os_info::get().version() {
            os_info::Version::Semantic(_, _, build) => *build,
            _ => 0,
        };
        if build >= 22000 {
            let effects = WindowEffectsConfig {
                effects: vec![Effect::Mica],
                ..Default::default()
            };
            return window.set_effects(effects).is_ok();
        }
        false
    }
    #[cfg(not(any(target_os = "macos", windows)))]
    {
        let _ = window;
        false
    }
}

pub fn run() {
    tauri::Builder::default()
        .plugin(tauri_plugin_single_instance::init(|app, _args, _cwd| {
            if let Some(w) = app.get_webview_window("main") {
                let _ = w.unminimize();
                let _ = w.set_focus();
            }
        }))
        .plugin(tauri_plugin_opener::init())
        .plugin(tauri_plugin_window_state::Builder::default().build())
        .setup(|app| {
            let path = Store::path_from_env();
            let store = Arc::new(Store::open(&path)?);

            // Vanhan Node-version (Line4r) data tuodaan kerran, vain oletuskantaan.
            if LegacyImport::applies_to(&path, &Store::default_path()) {
                if let Err(e) = LegacyImport::run(&LegacyImport::default_legacy_path(), &store) {
                    eprintln!("paja: legacy import failed: {e}");
                }
            }

            let handle = app.handle().clone();
            let watcher = ChangeWatcher::start(&path, Duration::from_millis(400), move || {
                let _ = handle.emit("paja://changed", ());
            });

            let window = app
                .get_webview_window("main")
                .ok_or("main window missing")?;
            let native_chrome = apply_window_chrome(&window);
            window.show()?;

            app.manage(AppState {
                store,
                native_chrome,
                _watcher: Mutex::new(Some(watcher)),
            });
            Ok(())
        })
        .invoke_handler(tauri::generate_handler![api, info, open_url])
        .run(tauri::generate_context!())
        .expect("Paja failed to start");
}
