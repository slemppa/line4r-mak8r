use std::collections::HashSet;

use rusqlite::types::Value;
use rusqlite::{params, params_from_iter, Connection};

use crate::areas::fetch_area;
use crate::models::{Actor, Issue, IssuePatch, IssueStatus, NewIssue, Result, StoreError};
use crate::projects::fetch_project;
use crate::store::{exists, log_activity, new_id, now_iso, query, query_one, Store};
use crate::text::non_empty;

/// Issue-kyselyn sarakkeet. Kaikki aliasoitu, koska JOIN tuo saman nimisiä sarakkeita.
pub(crate) const ISSUE_SELECT: &str = "
    SELECT i.id AS id, i.areaId AS areaId, a.key AS areaKey, i.number AS number, i.title AS title,
           i.description AS description, i.status AS status, i.priority AS priority,
           i.projectId AS projectId, i.cycleId AS cycleId, i.parentId AS parentId, i.dueDate AS dueDate,
           i.sortOrder AS sortOrder, i.createdAt AS createdAt, i.updatedAt AS updatedAt,
           i.completedAt AS completedAt, i.archivedAt AS archivedAt,
           (SELECT group_concat(il.labelId) FROM issue_labels AS il WHERE il.issueId = i.id) AS labelIds
    FROM issues AS i JOIN areas AS a ON a.id = i.areaId";

impl Store {
    /// Luo issuen. Numero otetaan alueen laskurista samassa `BEGIN IMMEDIATE` -transaktiossa.
    pub fn create_issue(&self, new: &NewIssue, actor: Actor) -> Result<Issue> {
        let title = non_empty(&new.title, "Issue title")?;
        let status = new.status.unwrap_or(IssueStatus::Backlog);
        self.write(|db| {
            let area = fetch_area(db, &new.area_id)?;
            validate_relations(
                db,
                &new.area_id,
                None,
                new.project_id.as_deref(),
                new.cycle_id.as_deref(),
                new.parent_id.as_deref(),
                &new.label_ids,
            )?;
            let number: i64 = query_one(
                db,
                "UPDATE areas SET issueCounter = issueCounter + 1 WHERE id = ? RETURNING issueCounter",
                [&new.area_id],
                |r| r.get(0),
            )?
            .ok_or_else(|| StoreError::not_found(format!("Area {} not found", new.area_id)))?;
            let (id, now) = (new_id(), now_iso());
            let completed = (status == IssueStatus::Done).then(|| now.clone());
            db.execute(
                "INSERT INTO issues (id, areaId, number, title, description, status, priority, projectId, cycleId,
                                     parentId, dueDate, createdAt, updatedAt, completedAt)
                 VALUES (?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?)",
                params![
                    id,
                    new.area_id,
                    number,
                    title,
                    new.description,
                    status.as_str(),
                    new.priority.raw(),
                    new.project_id,
                    new.cycle_id,
                    new.parent_id,
                    new.due_date,
                    now,
                    now,
                    completed
                ],
            )?;
            set_labels(db, &id, &new.label_ids)?;
            log_activity(db, actor, "issue", &id, &format!("created issue {}-{number}: {title}", area.key))?;
            fetch_issue(db, &id)
        })
    }

    pub fn update_issue(&self, id: &str, patch: &IssuePatch, actor: Actor) -> Result<Issue> {
        let new_title = patch
            .title
            .as_deref()
            .map(|t| non_empty(t, "Issue title"))
            .transpose()?;
        self.write(|db| {
            let mut issue = fetch_issue(db, id)?;
            // Validoidaan vain muuttuvat viittaukset: jo olemassa oleva (vaikka arkistoitu) projekti
            // tai yläissue ei estä muita muokkauksia.
            let new_project = patch.project_id.clone().flatten().filter(|p| Some(p) != issue.project_id.as_ref());
            let new_parent = patch.parent_id.clone().flatten().filter(|p| Some(p) != issue.parent_id.as_ref());
            validate_relations(
                db,
                &issue.area_id,
                Some(id),
                new_project.as_deref(),
                patch.cycle_id.clone().flatten().as_deref(),
                new_parent.as_deref(),
                patch.label_ids.as_deref().unwrap_or(&[]),
            )?;
            let mut changes: Vec<String> = Vec::new();
            let now = now_iso();
            if let Some(title) = new_title.filter(|t| *t != issue.title) {
                changes.push(format!("title: {title}"));
                issue.title = title;
            }
            if let Some(description) = patch.description.clone().filter(|d| *d != issue.description) {
                changes.push("description changed".into());
                issue.description = description;
            }
            if let Some(status) = patch.status.filter(|s| *s != issue.status) {
                changes.push(format!("status: {} → {}", issue.status.title(), status.title()));
                issue.status = status;
                issue.completed_at = (status == IssueStatus::Done).then(|| now.clone());
            }
            if let Some(priority) = patch.priority.filter(|p| *p != issue.priority) {
                changes.push(format!("priority: {} → {}", issue.priority.title(), priority.title()));
                issue.priority = priority;
            }
            if let Some(project_id) = patch.project_id.clone().filter(|p| *p != issue.project_id) {
                let name = match &project_id {
                    Some(pid) => fetch_project(db, pid)?.name,
                    None => "–".into(),
                };
                changes.push(format!("project: {name}"));
                issue.project_id = project_id;
            }
            if let Some(cycle_id) = patch.cycle_id.clone().filter(|c| *c != issue.cycle_id) {
                let name = match &cycle_id {
                    Some(cid) => query_one(db, "SELECT name FROM cycles WHERE id = ?", [cid], |r| r.get(0))?,
                    None => None,
                };
                changes.push(format!("cycle: {}", name.unwrap_or_else(|| "–".to_string())));
                issue.cycle_id = cycle_id;
            }
            if let Some(parent_id) = patch.parent_id.clone().filter(|p| *p != issue.parent_id) {
                let parent = match &parent_id {
                    Some(pid) => fetch_issue(db, pid)?.identifier,
                    None => "–".into(),
                };
                changes.push(format!("parent: {parent}"));
                issue.parent_id = parent_id;
            }
            if let Some(label_ids) = &patch.label_ids {
                let mut sorted = label_ids.clone();
                sorted.sort();
                if sorted != issue.label_ids {
                    changes.push("labels changed".into());
                    issue.label_ids = sorted;
                    set_labels(db, id, label_ids)?;
                }
            }
            if let Some(due) = patch.due_date.clone().filter(|d| *d != issue.due_date) {
                changes.push(format!(
                    "due date: {} → {}",
                    issue.due_date.as_deref().unwrap_or("–"),
                    due.as_deref().unwrap_or("–")
                ));
                issue.due_date = due;
            }
            if let Some(order) = patch.sort_order.filter(|o| *o != issue.sort_order) {
                changes.push("order".into());
                issue.sort_order = order;
            }
            if changes.is_empty() {
                return Ok(issue);
            }
            issue.updated_at = now.clone();
            db.execute(
                "UPDATE issues SET title = ?, description = ?, status = ?, priority = ?, projectId = ?, cycleId = ?,
                                   parentId = ?, dueDate = ?, sortOrder = ?, completedAt = ?, updatedAt = ?
                 WHERE id = ?",
                params![
                    issue.title,
                    issue.description,
                    issue.status.as_str(),
                    issue.priority.raw(),
                    issue.project_id,
                    issue.cycle_id,
                    issue.parent_id,
                    issue.due_date,
                    issue.sort_order,
                    issue.completed_at,
                    now,
                    id
                ],
            )?;
            log_activity(db, actor, "issue", id, &format!("{}: {}", issue.identifier, changes.join(", ")))?;
            Ok(issue)
        })
    }

    /// Hakee issuen tunnisteella, esim. "SISU-12" tai "sisu-12". Arkistoitu issue löytyy
    /// vain, kun `include_archived` on tosi.
    pub fn issue_by_identifier(&self, identifier: &str, include_archived: bool) -> Result<Issue> {
        let normalized = identifier.trim().to_uppercase();
        let not_found = || StoreError::not_found(format!("Issue {normalized} not found"));
        let (key, number) = normalized.rsplit_once('-').ok_or_else(not_found)?;
        let number: i64 = number.parse().map_err(|_| not_found())?;
        let archived = if include_archived {
            ""
        } else {
            " AND i.archivedAt IS NULL"
        };
        let sql = format!("{ISSUE_SELECT} WHERE a.key = ? AND i.number = ?{archived}");
        self.read(|db| {
            query_one(db, &sql, params![key, number], Issue::from_row)?.ok_or_else(not_found)
        })
    }

    /// Issue sisäisellä id:llä (myös arkistoitu).
    pub fn issue(&self, id: &str) -> Result<Issue> {
        self.read(|db| fetch_issue(db, id))
    }

    /// Arkistoimattomat issuet, valinnaisesti alueen tai projektin mukaan rajattuna.
    pub fn issues(&self, area_id: Option<&str>, project_id: Option<&str>) -> Result<Vec<Issue>> {
        let mut sql = format!("{ISSUE_SELECT} WHERE i.archivedAt IS NULL");
        let mut args: Vec<Value> = Vec::new();
        if let Some(area_id) = area_id {
            sql += " AND i.areaId = ?";
            args.push(area_id.to_string().into());
        }
        if let Some(project_id) = project_id {
            sql += " AND i.projectId = ?";
            args.push(project_id.to_string().into());
        }
        sql += " ORDER BY a.sortOrder, i.number";
        self.read(|db| query(db, &sql, params_from_iter(args), Issue::from_row))
    }

    /// Arkistoi issuen (pysyvää poistoa ei ole).
    pub fn archive_issue(&self, id: &str, actor: Actor) -> Result<()> {
        self.write(|db| {
            let issue = fetch_issue(db, id)?;
            if issue.archived_at.is_some() {
                return Ok(());
            }
            let now = now_iso();
            db.execute(
                "UPDATE issues SET archivedAt = ?, updatedAt = ? WHERE id = ?",
                params![now, now, id],
            )?;
            log_activity(
                db,
                actor,
                "issue",
                id,
                &format!("archived issue {}", issue.identifier),
            )
        })
    }

    /// Palauttaa arkistoidun issuen.
    pub fn restore_issue(&self, id: &str, actor: Actor) -> Result<()> {
        self.write(|db| {
            let issue = fetch_issue(db, id)?;
            if issue.archived_at.is_none() {
                return Ok(());
            }
            db.execute(
                "UPDATE issues SET archivedAt = NULL, updatedAt = ? WHERE id = ?",
                params![now_iso(), id],
            )?;
            log_activity(
                db,
                actor,
                "issue",
                id,
                &format!("restored issue {}", issue.identifier),
            )
        })
    }
}

pub(crate) fn fetch_issue(db: &Connection, id: &str) -> Result<Issue> {
    query_one(
        db,
        &format!("{ISSUE_SELECT} WHERE i.id = ?"),
        [id],
        Issue::from_row,
    )?
    .ok_or_else(|| StoreError::not_found(format!("Issue {id} not found")))
}

fn set_labels(db: &Connection, issue_id: &str, label_ids: &[String]) -> Result<()> {
    db.execute("DELETE FROM issue_labels WHERE issueId = ?", [issue_id])?;
    let unique: HashSet<&String> = label_ids.iter().collect();
    for label_id in unique {
        db.execute(
            "INSERT INTO issue_labels (issueId, labelId) VALUES (?, ?)",
            params![issue_id, label_id],
        )?;
    }
    Ok(())
}

/// Tarkistaa, että viitatut kohteet ovat olemassa, projekti/yläissue ovat samalla alueella
/// eivätkä ole arkistoituja.
fn validate_relations(
    db: &Connection,
    area_id: &str,
    issue_id: Option<&str>,
    project_id: Option<&str>,
    cycle_id: Option<&str>,
    parent_id: Option<&str>,
    label_ids: &[String],
) -> Result<()> {
    if let Some(project_id) = project_id {
        let project = fetch_project(db, project_id)?;
        if project.archived_at.is_some() {
            return Err(StoreError::invalid(format!(
                "Project {} is archived",
                project.name
            )));
        }
        if project.area_id != area_id {
            return Err(StoreError::invalid(format!(
                "Project {} belongs to a different area than the issue",
                project.name
            )));
        }
    }
    if let Some(cycle_id) = cycle_id {
        if !exists(db, "SELECT 1 FROM cycles WHERE id = ?", [cycle_id])? {
            return Err(StoreError::not_found(format!("Cycle {cycle_id} not found")));
        }
    }
    if let Some(parent_id) = parent_id {
        if Some(parent_id) == issue_id {
            return Err(StoreError::invalid("An issue can’t be its own parent"));
        }
        let parent = fetch_issue(db, parent_id)?;
        if parent.archived_at.is_some() {
            return Err(StoreError::invalid(format!(
                "Parent issue {} is archived",
                parent.identifier
            )));
        }
        if parent.area_id != area_id {
            return Err(StoreError::invalid(format!(
                "Parent issue {} belongs to a different area",
                parent.identifier
            )));
        }
        // Estä kehä: yläissuen esivanhemmissa ei saa olla tätä issueta.
        if let Some(issue_id) = issue_id {
            let mut cursor = parent.parent_id.clone();
            let mut seen = HashSet::new();
            while let Some(current) = cursor {
                if current == issue_id {
                    return Err(StoreError::invalid("That parent would create a cycle"));
                }
                if !seen.insert(current.clone()) {
                    break;
                }
                cursor = query_one(
                    db,
                    "SELECT parentId FROM issues WHERE id = ?",
                    [&current],
                    |r| r.get::<_, Option<String>>(0),
                )?
                .flatten();
            }
        }
    }
    for label_id in label_ids {
        if !exists(db, "SELECT 1 FROM labels WHERE id = ?", [label_id])? {
            return Err(StoreError::not_found(format!("Label {label_id} not found")));
        }
    }
    Ok(())
}
