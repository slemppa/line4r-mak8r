//! Paja-ydin: SQLite-tietokanta, mallit, kirjoituspolut ja näkymien kyselyt.
//!
//! Sama tietokanta (`paja.sqlite`) palvelee työpöytäsovellusta ja `paja-mcp`-palvelinta.
//! Kaikki kirjoitukset kirjaavat aktiviteettirivin tekijällä (`Actor`), ja Claude-tekijän
//! muutokset näkyvät sovelluksen Inboxissa.

mod activity_summary;
mod areas;
mod brief;
mod details;
mod issues;
mod legacy_import;
mod misc;
mod models;
mod projects;
mod queries;
mod schema;
mod store;
mod text;
mod watcher;

pub use activity_summary::english_summary;
pub use brief::Brief;
pub use details::{ActivityTarget, IssueDetail, ProjectDetail};
pub use legacy_import::{ImportReport, LegacyImport};
pub use models::*;
pub use queries::{
    ActivityItem, AreaOverview, CycleSection, IssueGroup, IssueNode, IssueTab, ProjectRow,
    Readiness, SearchHit, SearchKind, ShapingRow, SidebarSnapshot,
};
pub use store::{new_id, now_iso, Store};
pub use text::{fold, same_text};
pub use watcher::ChangeWatcher;
