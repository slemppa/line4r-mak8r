//! Käyttöliittymän komennot. Frontti kutsuu yhtä komentoa nimellä ja JSON-argumenteilla;
//! Tauri-sovellus ja kehityspalvelin välittävät kutsun tänne, joten molemmat käyttävät
//! täsmälleen samaa rajapintaa. Kaikki kirjoitukset tehdään tekijällä `Actor::Sami`.

use chrono::{Duration, Utc};
use paja_core::{
    ActivityItem, Actor, CommentKind, IssuePatch, IssueTab, NewIssue, ProjectPatch, ProjectStatus,
    Store, StoreError,
};
use serde::de::DeserializeOwned;
use serde::Deserialize;
use serde_json::{json, Value};

/// Ajaa komennon ja palauttaa tuloksen JSONina. Virhe on käyttäjälle näytettävä viesti.
pub fn dispatch(store: &Store, cmd: &str, args: Value) -> Result<Value, String> {
    run(store, cmd, args).map_err(|e| e.to_string())
}

#[derive(Debug)]
enum ApiError {
    Store(StoreError),
    Args(String),
}

impl std::fmt::Display for ApiError {
    fn fmt(&self, f: &mut std::fmt::Formatter<'_>) -> std::fmt::Result {
        match self {
            ApiError::Store(e) => write!(f, "{e}"),
            ApiError::Args(e) => write!(f, "{e}"),
        }
    }
}

impl From<StoreError> for ApiError {
    fn from(e: StoreError) -> Self {
        ApiError::Store(e)
    }
}

type R = Result<Value, ApiError>;

fn parse<T: DeserializeOwned>(cmd: &str, args: Value) -> Result<T, ApiError> {
    let args = if args.is_null() { json!({}) } else { args };
    serde_json::from_value(args)
        .map_err(|e| ApiError::Args(format!("Invalid arguments for {cmd}: {e}")))
}

fn ok<T: serde::Serialize>(value: T) -> R {
    serde_json::to_value(value).map_err(|e| ApiError::Args(e.to_string()))
}

#[derive(Deserialize)]
#[serde(rename_all = "camelCase")]
struct Id {
    id: String,
}

#[derive(Deserialize)]
#[serde(rename_all = "camelCase")]
struct AreaTab {
    area_id: Option<String>,
    tab: IssueTab,
}

#[derive(Deserialize, Default)]
#[serde(rename_all = "camelCase", default)]
struct Scope {
    area_id: Option<String>,
    project_id: Option<String>,
}

#[derive(Deserialize)]
#[serde(rename_all = "camelCase")]
struct NewArea {
    name: String,
    key: String,
    #[serde(default)]
    color: String,
    #[serde(default)]
    icon: String,
}

#[derive(Deserialize)]
#[serde(rename_all = "camelCase")]
struct UpdateArea {
    id: String,
    name: Option<String>,
    key: Option<String>,
    color: Option<String>,
    icon: Option<String>,
}

#[derive(Deserialize)]
#[serde(rename_all = "camelCase")]
struct NewProject {
    area_id: String,
    name: String,
    status: Option<ProjectStatus>,
    appetite: Option<String>,
    target_date: Option<String>,
    brief: Option<String>,
}

#[derive(Deserialize)]
#[serde(rename_all = "camelCase")]
struct Patch<T> {
    id: String,
    patch: T,
}

#[derive(Deserialize)]
#[serde(rename_all = "camelCase")]
struct SaveBrief {
    project_id: String,
    markdown: String,
}

#[derive(Deserialize)]
#[serde(rename_all = "camelCase")]
struct CreateIssue {
    issue: NewIssue,
}

#[derive(Deserialize)]
#[serde(rename_all = "camelCase")]
struct AddComment {
    issue_id: Option<String>,
    project_id: Option<String>,
    body: String,
    kind: Option<CommentKind>,
}

#[derive(Deserialize)]
#[serde(rename_all = "camelCase")]
struct NewLabel {
    name: String,
    #[serde(default)]
    color: String,
}

#[derive(Deserialize)]
#[serde(rename_all = "camelCase")]
struct NewCycle {
    name: String,
    starts_on: String,
    ends_on: String,
}

#[derive(Deserialize)]
#[serde(rename_all = "camelCase")]
struct SaveDoc {
    id: Option<String>,
    area_id: Option<String>,
    project_id: Option<String>,
    #[serde(default)]
    title: String,
    #[serde(default)]
    body: String,
}

#[derive(Deserialize)]
#[serde(rename_all = "camelCase")]
struct Search {
    query: String,
    limit: Option<usize>,
}

#[derive(Deserialize)]
#[serde(rename_all = "camelCase")]
struct Inbox {
    days: Option<i64>,
}

#[derive(Deserialize)]
#[serde(rename_all = "camelCase")]
struct Entity {
    entity_type: String,
    entity_id: String,
    limit: Option<usize>,
}

#[derive(Deserialize)]
#[serde(rename_all = "camelCase")]
struct Identifier {
    identifier: String,
}

fn run(store: &Store, cmd: &str, args: Value) -> R {
    let me = Actor::Sami;
    match cmd {
        // Lukukomennot
        "sidebar" => ok(store.sidebar()?),
        "issues" => {
            let a: AreaTab = parse(cmd, args)?;
            match a.area_id {
                Some(area) => ok(store.area_issues(&area, a.tab)?),
                None => ok(store.my_issues(a.tab)?),
            }
        }
        "areaOverview" => ok(store.area_overview(&parse::<Id>(cmd, args)?.id)?),
        "projectRows" => ok(store.project_rows(parse::<Scope>(cmd, args)?.area_id.as_deref())?),
        "shapingRows" => ok(store.shaping_rows()?),
        "cycleSections" => ok(store.cycle_sections()?),
        "inbox" => {
            let days = parse::<Inbox>(cmd, args)?.days.unwrap_or(30);
            ok(store.inbox(Utc::now() - Duration::days(days))?)
        }
        "activityFor" => {
            let e: Entity = parse(cmd, args)?;
            ok(store.activity_for(&e.entity_type, &e.entity_id, e.limit.unwrap_or(50))?)
        }
        "activityTarget" => {
            let e: Entity = parse(cmd, args)?;
            let item = ActivityItem {
                id: String::new(),
                actor: Actor::Sami,
                entity_type: e.entity_type,
                entity_id: e.entity_id,
                summary: String::new(),
                display_summary: String::new(),
                created_at: String::new(),
                read_at: None,
            };
            ok(store.activity_target(&item)?)
        }
        "search" => {
            let s: Search = parse(cmd, args)?;
            ok(store.search(&s.query, s.limit.unwrap_or(20))?)
        }
        "issueDetail" => ok(store.issue_detail(&parse::<Id>(cmd, args)?.id)?),
        "issueByIdentifier" => {
            ok(store.issue_by_identifier(&parse::<Identifier>(cmd, args)?.identifier, false)?)
        }
        "projectDetail" => ok(store.project_detail(&parse::<Id>(cmd, args)?.id)?),
        "doc" => ok(store.doc(&parse::<Id>(cmd, args)?.id)?),
        "docs" => {
            let s: Scope = parse(cmd, args)?;
            ok(store.docs(s.area_id.as_deref(), s.project_id.as_deref())?)
        }
        "labels" => ok(store.labels()?),
        "cycles" => ok(store.cycles()?),
        "projects" => ok(store.projects(parse::<Scope>(cmd, args)?.area_id.as_deref())?),
        "unreadInbox" => ok(store.unread_inbox_count()?),

        // Kirjoituskomennot
        "createArea" => {
            let a: NewArea = parse(cmd, args)?;
            ok(store.create_area(&a.name, &a.key, &a.color, &a.icon, me)?)
        }
        "updateArea" => {
            let a: UpdateArea = parse(cmd, args)?;
            ok(store.update_area(
                &a.id,
                a.name.as_deref(),
                a.key.as_deref(),
                a.color.as_deref(),
                a.icon.as_deref(),
                me,
            )?)
        }
        "archiveArea" => ok(store.archive_area(&parse::<Id>(cmd, args)?.id, me)?),
        "createProject" => {
            let p: NewProject = parse(cmd, args)?;
            ok(store.create_project(
                &p.area_id,
                &p.name,
                p.status.unwrap_or(ProjectStatus::Backlog),
                p.appetite.as_deref().filter(|a| !a.trim().is_empty()),
                p.target_date.as_deref().filter(|d| !d.is_empty()),
                p.brief.as_deref(),
                me,
            )?)
        }
        "updateProject" => {
            let p: Patch<ProjectPatch> = parse(cmd, args)?;
            ok(store.update_project(&p.id, &p.patch, me)?)
        }
        "saveBrief" => {
            let b: SaveBrief = parse(cmd, args)?;
            ok(store.save_brief(&b.project_id, &b.markdown, me)?)
        }
        "archiveProject" => ok(store.archive_project(&parse::<Id>(cmd, args)?.id, me)?),
        "createIssue" => ok(store.create_issue(&parse::<CreateIssue>(cmd, args)?.issue, me)?),
        "updateIssue" => {
            let p: Patch<IssuePatch> = parse(cmd, args)?;
            ok(store.update_issue(&p.id, &p.patch, me)?)
        }
        "archiveIssue" => ok(store.archive_issue(&parse::<Id>(cmd, args)?.id, me)?),
        "restoreIssue" => ok(store.restore_issue(&parse::<Id>(cmd, args)?.id, me)?),
        "addComment" => {
            let c: AddComment = parse(cmd, args)?;
            ok(store.add_comment(
                c.issue_id.as_deref(),
                c.project_id.as_deref(),
                &c.body,
                c.kind.unwrap_or(CommentKind::Note),
                me,
            )?)
        }
        "createLabel" => {
            let l: NewLabel = parse(cmd, args)?;
            ok(store.create_label(&l.name, &l.color, me)?)
        }
        "createCycle" => {
            let c: NewCycle = parse(cmd, args)?;
            ok(store.create_cycle(&c.name, &c.starts_on, &c.ends_on, me)?)
        }
        "saveDoc" => {
            let d: SaveDoc = parse(cmd, args)?;
            ok(store.save_doc(
                d.id.as_deref(),
                d.area_id.as_deref(),
                d.project_id.as_deref(),
                &d.title,
                &d.body,
                me,
            )?)
        }
        "archiveDoc" => ok(store.archive_doc(&parse::<Id>(cmd, args)?.id, me)?),
        "markInboxRead" => ok(store.mark_inbox_read()?),
        other => Err(ApiError::Args(format!("Unknown command: {other}"))),
    }
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn round_trip() {
        let dir = tempfile::tempdir().unwrap();
        let store = Store::open(dir.path().join("p.sqlite")).unwrap();
        let area = dispatch(&store, "createArea", json!({"name": "Sisu", "key": "sisu"})).unwrap();
        let area_id = area["id"].as_str().unwrap();
        let issue = dispatch(
            &store,
            "createIssue",
            json!({"issue": {"areaId": area_id, "title": "Hei", "status": "todo", "priority": 1}}),
        )
        .unwrap();
        assert_eq!(issue["identifier"], "SISU-1");
        let patched = dispatch(
            &store,
            "updateIssue",
            json!({"id": issue["id"], "patch": {"status": "done", "dueDate": "2026-01-01"}}),
        )
        .unwrap();
        assert_eq!(patched["status"], "done");
        let groups = dispatch(&store, "issues", json!({"tab": "all"})).unwrap();
        assert_eq!(groups[0]["status"], "done");
        let sidebar = dispatch(&store, "sidebar", Value::Null).unwrap();
        assert_eq!(sidebar["areas"][0]["key"], "SISU");
        assert!(dispatch(&store, "nope", Value::Null)
            .unwrap_err()
            .contains("Unknown command"));
        assert!(dispatch(&store, "issueDetail", json!({}))
            .unwrap_err()
            .contains("Invalid arguments"));
        let target = dispatch(
            &store,
            "activityTarget",
            json!({"entityType": "issue", "entityId": "x"}),
        )
        .unwrap();
        assert_eq!(target, json!({"kind": "issue", "id": "x"}));
    }
}
