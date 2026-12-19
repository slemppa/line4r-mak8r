use std::collections::HashMap;
use std::path::{Component, Path, PathBuf};

use rusqlite::params;
use serde::Serialize;
use serde_json::Value;

use crate::areas::validated_area_key;
use crate::models::{IssueStatus, Priority, Result, StoreError};
use crate::store::{data_dir, exists, now_iso, query_one, Store};

/// Mitä tuonnissa tehtiin.
#[derive(Clone, Debug, Default, PartialEq, Eq, Serialize)]
pub struct ImportReport {
    /// `true`, jos mitään ei tuotu: tuonti on jo tehty tai tiedostoa ei ole.
    pub skipped: bool,
    pub areas: usize,
    pub issues: usize,
    pub labels: usize,
    pub comments: usize,
    pub docs: usize,
    pub activity: usize,
}

/// Kertaluonteinen tuonti Node-version (Line4r) `data.json`-tiedostosta.
///
/// Vanha `project` tuodaan alueeksi ja issueiden `projectId` muutetaan `areaId`:ksi. Docit liitetään
/// alueeseen, kommentit tuodaan tekijällä `sami` ja lajilla `note`. Id:t säilyvät. Tuonti ajetaan vain,
/// jos `meta.legacyImported` puuttuu; onnistunut tuonti asettaa sen samassa transaktiossa.
pub struct LegacyImport;

const META_KEY: &str = "legacyImported";
/// Oletusikoni (SF Symbol -nimi), jota myös käyttöliittymä ymmärtää.
pub(crate) const FALLBACK_SYMBOL: &str = "square.grid.2x2";

impl LegacyImport {
    /// Node-version datan oletuspolku: käyttäjän datahakemisto / `Line4r/data.json`.
    pub fn default_legacy_path() -> PathBuf {
        data_dir().join("Line4r").join("data.json")
    }

    /// Tuodaanko vanha data tähän kantaan: vain oletuskantaan. `PAJA_DB`:llä avatut kehitys- ja
    /// testikannat eivät saa oikeaa dataa.
    pub fn applies_to(database_path: &Path, default_path: &Path) -> bool {
        normalize(database_path) == normalize(default_path)
    }

    pub fn run(json_path: &Path, store: &Store) -> Result<ImportReport> {
        let mut report = ImportReport::default();
        if store.read(|db| exists(db, "SELECT 1 FROM meta WHERE key = ?", [META_KEY]))?
            || !json_path.exists()
        {
            report.skipped = true;
            return Ok(report);
        }
        let data = std::fs::read(json_path)
            .map_err(|e| StoreError::Io(format!("Couldn’t read {}: {e}", json_path.display())))?;
        let root: Value = serde_json::from_slice(&data)
            .map_err(|e| StoreError::invalid(format!("data.json is not valid JSON: {e}")))?;
        if !root.is_object() {
            return Err(StoreError::invalid(format!(
                "data.json is not a JSON object: {}",
                json_path.display()
            )));
        }

        store.write(|db| {
            // Toinen prosessi on voinut tuoda välissä.
            if exists(db, "SELECT 1 FROM meta WHERE key = ?", [META_KEY])? {
                report.skipped = true;
                return Ok(report);
            }
            let now = now_iso();

            // Alueet (vanhat projektit). Vanha id → alueen id kannassa.
            let mut area_ids: HashMap<String, String> = HashMap::new();
            for (index, p) in objects(&root["projects"]).enumerate() {
                let Some(old_id) = string(&p["id"]) else { continue };
                let key = string(&p["key"]).unwrap_or_default().trim().to_uppercase();
                if let Some(existing) = query_one::<String, _>(
                    db,
                    "SELECT id FROM areas WHERE id = ? OR key = ?",
                    params![old_id, key],
                    |r| r.get(0),
                )? {
                    db.execute(
                        "UPDATE areas SET issueCounter = MAX(issueCounter, ?) WHERE id = ?",
                        params![int(&p["issueCounter"]).unwrap_or(0), existing],
                    )?;
                    area_ids.insert(old_id, existing);
                    continue;
                }
                let valid_key = validated_area_key(&key)?;
                let name = non_empty(string(&p["name"])).unwrap_or_else(|| valid_key.clone());
                db.execute(
                    "INSERT INTO areas (id, key, name, color, icon, sortOrder, issueCounter, createdAt, updatedAt)
                     VALUES (?, ?, ?, ?, ?, ?, ?, ?, ?)",
                    params![
                        old_id,
                        valid_key,
                        name,
                        string(&p["color"]).unwrap_or_default(),
                        symbol_name_for_legacy_icon(string(&p["icon"]).as_deref()),
                        int(&p["order"]).unwrap_or(index as i64),
                        int(&p["issueCounter"]).unwrap_or(0),
                        string(&p["createdAt"]).unwrap_or_else(|| now.clone()),
                        string(&p["updatedAt"]).unwrap_or_else(|| now.clone()),
                    ],
                )?;
                area_ids.insert(old_id.clone(), old_id);
                report.areas += 1;
            }

            // Labelit. Saman niminen olemassa oleva label otetaan käyttöön.
            let mut label_ids: HashMap<String, String> = HashMap::new();
            for l in objects(&root["labels"]) {
                let (Some(old_id), Some(name)) = (string(&l["id"]), non_empty(string(&l["name"]))) else { continue };
                if let Some(existing) = query_one::<String, _>(
                    db,
                    "SELECT id FROM labels WHERE id = ? OR name = ?",
                    params![old_id, name],
                    |r| r.get(0),
                )? {
                    label_ids.insert(old_id, existing);
                    continue;
                }
                db.execute(
                    "INSERT INTO labels (id, name, color, createdAt) VALUES (?, ?, ?, ?)",
                    params![
                        old_id,
                        name,
                        string(&l["color"]).unwrap_or_default(),
                        string(&l["createdAt"]).unwrap_or_else(|| now.clone())
                    ],
                )?;
                label_ids.insert(old_id.clone(), old_id);
                report.labels += 1;
            }

            // Issuet. parentId asetetaan vasta, kun kaikki issuet ovat kannassa.
            let mut imported: std::collections::HashSet<String> = Default::default();
            let mut parents: Vec<(String, String)> = Vec::new();
            for (index, i) in objects(&root["issues"]).enumerate() {
                let Some(id) = string(&i["id"]) else { continue };
                let old_area = string(&i["projectId"]).or_else(|| string(&i["areaId"]));
                let Some(area_id) = old_area.and_then(|a| area_ids.get(&a).cloned()) else { continue };
                if exists(db, "SELECT 1 FROM issues WHERE id = ?", [&id])? {
                    continue;
                }
                let mut number = int(&i["number"]).unwrap_or(0);
                let taken = number <= 0
                    || exists(db, "SELECT 1 FROM issues WHERE areaId = ? AND number = ?", params![area_id, number])?;
                if taken {
                    number = query_one(
                        db,
                        "UPDATE areas SET issueCounter = issueCounter + 1 WHERE id = ? RETURNING issueCounter",
                        [&area_id],
                        |r| r.get(0),
                    )?
                    .unwrap_or(1);
                } else {
                    db.execute(
                        "UPDATE areas SET issueCounter = MAX(issueCounter, ?) WHERE id = ?",
                        params![number, area_id],
                    )?;
                }
                let status = issue_status(string(&i["status"]).as_deref());
                let priority = int(&i["priority"]).and_then(Priority::from_i64).unwrap_or_default();
                let created_at = string(&i["createdAt"]).unwrap_or_else(|| now.clone());
                let completed_at = string(&i["completedAt"]).or_else(|| {
                    (status == IssueStatus::Done).then(|| string(&i["updatedAt"]).unwrap_or_else(|| now.clone()))
                });
                db.execute(
                    "INSERT INTO issues (id, areaId, number, title, description, status, priority, dueDate,
                                         sortOrder, createdAt, updatedAt, completedAt)
                     VALUES (?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?)",
                    params![
                        id,
                        area_id,
                        number,
                        non_empty(string(&i["title"])).unwrap_or_else(|| "(untitled)".into()),
                        string(&i["description"]).unwrap_or_default(),
                        status.as_str(),
                        priority.raw(),
                        string(&i["dueDate"]),
                        int(&i["order"]).unwrap_or(index as i64),
                        created_at,
                        string(&i["updatedAt"]).unwrap_or_else(|| created_at.clone()),
                        completed_at
                    ],
                )?;
                for old_label in i["labelIds"].as_array().into_iter().flatten().filter_map(string) {
                    if let Some(label_id) = label_ids.get(&old_label) {
                        db.execute(
                            "INSERT OR IGNORE INTO issue_labels (issueId, labelId) VALUES (?, ?)",
                            params![id, label_id],
                        )?;
                    }
                }
                if let Some(parent) = string(&i["parentId"]) {
                    parents.push((id.clone(), parent));
                }
                imported.insert(id);
                report.issues += 1;
            }
            for (child, parent) in parents {
                db.execute(
                    "UPDATE issues SET parentId = ? WHERE id = ? AND EXISTS (SELECT 1 FROM issues WHERE id = ?)",
                    params![parent, child, parent],
                )?;
            }

            // Kommentit: tekijä sami, laji note. Orvot (issue puuttuu) ohitetaan.
            for c in objects(&root["comments"]) {
                let (Some(id), Some(issue_id), Some(body)) =
                    (string(&c["id"]), string(&c["issueId"]), non_empty(string(&c["body"])))
                else {
                    continue;
                };
                if !exists(db, "SELECT 1 FROM issues WHERE id = ?", [&issue_id])?
                    || exists(db, "SELECT 1 FROM comments WHERE id = ?", [&id])?
                {
                    continue;
                }
                let created_at = string(&c["createdAt"]).unwrap_or_else(|| now.clone());
                db.execute(
                    "INSERT INTO comments (id, issueId, body, kind, author, createdAt, updatedAt)
                     VALUES (?, ?, ?, 'note', 'sami', ?, ?)",
                    params![id, issue_id, body, created_at, string(&c["updatedAt"]).unwrap_or_else(|| created_at.clone())],
                )?;
                report.comments += 1;
            }

            // Docit liitetään alueeseen.
            for d in objects(&root["docs"]) {
                let Some(id) = string(&d["id"]) else { continue };
                if exists(db, "SELECT 1 FROM docs WHERE id = ?", [&id])? {
                    continue;
                }
                let area_id = string(&d["projectId"])
                    .or_else(|| string(&d["areaId"]))
                    .and_then(|a| area_ids.get(&a).cloned());
                let created_at = string(&d["createdAt"]).unwrap_or_else(|| now.clone());
                db.execute(
                    "INSERT INTO docs (id, areaId, title, body, createdAt, updatedAt) VALUES (?, ?, ?, ?, ?, ?)",
                    params![
                        id,
                        area_id,
                        string(&d["title"]).unwrap_or_default(),
                        string(&d["body"]).unwrap_or_default(),
                        created_at,
                        string(&d["updatedAt"]).unwrap_or_else(|| created_at.clone())
                    ],
                )?;
                report.docs += 1;
            }

            // Aktiviteetti: vanhassa datassa ei ole tekijää, joten sami. readAt asetetaan,
            // jotta vanha historia ei ilmesty Inboxiin lukemattomana.
            for a in objects(&root["activity"]) {
                let (Some(id), Some(issue_id)) = (string(&a["id"]), string(&a["issueId"])) else { continue };
                if !imported.contains(&issue_id) || exists(db, "SELECT 1 FROM activity WHERE id = ?", [&id])? {
                    continue;
                }
                db.execute(
                    "INSERT INTO activity (id, actor, entityType, entityId, summary, createdAt, readAt)
                     VALUES (?, 'sami', 'issue', ?, ?, ?, ?)",
                    params![
                        id,
                        issue_id,
                        non_empty(string(&a["text"])).unwrap_or_else(|| "change".into()),
                        string(&a["createdAt"]).unwrap_or_else(|| now.clone()),
                        now
                    ],
                )?;
                report.activity += 1;
            }

            db.execute("INSERT INTO meta (key, value) VALUES (?, ?)", params![META_KEY, now])?;
            Ok(report)
        })
    }
}

/// Muuntaa vanhan ikonin SF Symbol -nimeksi. Tunnetut emojit muunnetaan, muut ei-ASCII-ikonit
/// ja tyhjä korvataan oletussymbolilla, ASCII-nimi säilyy.
pub(crate) fn symbol_name_for_legacy_icon(raw: Option<&str>) -> String {
    let icon = raw.unwrap_or("").trim();
    // Variaatiovalitsin (U+FE0F) erottaa emojiesityksen, esim. "▶️" → "▶".
    let base: String = icon.chars().filter(|c| *c != '\u{FE0F}').collect();
    match base.as_str() {
        "🧠" => return "brain.head.profile".into(),
        "🧭" => return "map".into(),
        "🦔" => return "pawprint".into(),
        "▶" => return "play.rectangle".into(),
        _ => {}
    }
    if !icon.is_empty() && icon.is_ascii() {
        icon.to_string()
    } else {
        FALLBACK_SYMBOL.into()
    }
}

fn normalize(path: &Path) -> PathBuf {
    let mut out = PathBuf::new();
    for component in path.components() {
        match component {
            Component::CurDir => {}
            Component::ParentDir => {
                out.pop();
            }
            other => out.push(other.as_os_str()),
        }
    }
    out
}

fn objects(value: &Value) -> impl Iterator<Item = &Value> {
    value
        .as_array()
        .into_iter()
        .flatten()
        .filter(|v| v.is_object())
}

fn string(value: &Value) -> Option<String> {
    match value {
        Value::String(s) => Some(s.clone()),
        Value::Number(n) => Some(n.to_string()),
        _ => None,
    }
}

fn int(value: &Value) -> Option<i64> {
    match value {
        Value::Number(n) => n.as_i64().or_else(|| n.as_f64().map(|f| f as i64)),
        Value::String(s) => s.parse().ok(),
        _ => None,
    }
}

fn non_empty(value: Option<String>) -> Option<String> {
    value
        .map(|s| s.trim().to_string())
        .filter(|s| !s.is_empty())
}

/// Node-version tilat (`in_progress`, `in_review`) ja uudet nimet; tuntematon → backlog.
fn issue_status(raw: Option<&str>) -> IssueStatus {
    match raw {
        Some("in_progress") => IssueStatus::InProgress,
        Some("in_review") => IssueStatus::InReview,
        Some(raw) => IssueStatus::parse(raw).unwrap_or(IssueStatus::Backlog),
        None => IssueStatus::Backlog,
    }
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn legacy_icons() {
        assert_eq!(
            symbol_name_for_legacy_icon(Some("🧠")),
            "brain.head.profile"
        );
        assert_eq!(symbol_name_for_legacy_icon(Some("▶️")), "play.rectangle");
        assert_eq!(symbol_name_for_legacy_icon(Some("hammer")), "hammer");
        assert_eq!(symbol_name_for_legacy_icon(Some("🎉")), FALLBACK_SYMBOL);
        assert_eq!(symbol_name_for_legacy_icon(None), FALLBACK_SYMBOL);
    }

    #[test]
    fn path_comparison() {
        assert!(LegacyImport::applies_to(
            Path::new("/a/b/../b/c.sqlite"),
            Path::new("/a/b/c.sqlite")
        ));
        assert!(!LegacyImport::applies_to(
            Path::new("/tmp/x.sqlite"),
            Path::new("/a/b/c.sqlite")
        ));
    }
}
