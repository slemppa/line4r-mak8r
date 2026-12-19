use chrono::NaiveDate;
use rusqlite::types::Value;
use rusqlite::{params, params_from_iter, Connection};

use crate::areas::fetch_area;
use crate::issues::fetch_issue;
use crate::models::{Actor, Comment, CommentKind, Cycle, Doc, Label, Result, StoreError};
use crate::projects::fetch_project;
use crate::store::{day_string, log_activity, new_id, now_iso, query, query_one, today, Store};
use crate::text::{non_empty, snippet, validated_day};

// MARK: - Kommentit

impl Store {
    /// Lisää kommentin issueen tai projektiin. Täsmälleen toinen id:istä on annettava.
    pub fn add_comment(
        &self,
        issue_id: Option<&str>,
        project_id: Option<&str>,
        body: &str,
        kind: CommentKind,
        actor: Actor,
    ) -> Result<Comment> {
        if issue_id.is_some() == project_id.is_some() {
            return Err(StoreError::invalid(
                "A comment belongs to either an issue or a project, not both or neither",
            ));
        }
        let body = non_empty(body, "Comment")?;
        self.write(|db| {
            let target = if let Some(issue_id) = issue_id {
                let issue = fetch_issue(db, issue_id)?;
                if issue.archived_at.is_some() {
                    return Err(StoreError::invalid(format!(
                        "Issue {} is archived and can’t be commented on",
                        issue.identifier
                    )));
                }
                issue.identifier
            } else {
                format!("project {}", fetch_project(db, project_id.unwrap_or_default())?.name)
            };
            let (id, now) = (new_id(), now_iso());
            db.execute(
                "INSERT INTO comments (id, issueId, projectId, body, kind, author, createdAt, updatedAt)
                 VALUES (?, ?, ?, ?, ?, ?, ?, ?)",
                params![id, issue_id, project_id, body, kind.as_str(), actor.as_str(), now, now],
            )?;
            let label = if kind == CommentKind::Note {
                String::new()
            } else {
                format!(" ({})", kind.title().to_lowercase())
            };
            log_activity(db, actor, "comment", &id, &format!("commented on {target}{label}: {}", snippet(&body, 80)))?;
            fetch_comment(db, &id)
        })
    }

    /// Issuen arkistoimattomat kommentit vanhimmasta uusimpaan, valinnaisesti lajin mukaan.
    pub fn comments_for_issue(
        &self,
        issue_id: &str,
        kind: Option<CommentKind>,
    ) -> Result<Vec<Comment>> {
        self.comments("issueId", issue_id, kind)
    }

    /// Projektin arkistoimattomat kommentit vanhimmasta uusimpaan, valinnaisesti lajin mukaan.
    pub fn comments_for_project(
        &self,
        project_id: &str,
        kind: Option<CommentKind>,
    ) -> Result<Vec<Comment>> {
        self.comments("projectId", project_id, kind)
    }

    fn comments(&self, column: &str, id: &str, kind: Option<CommentKind>) -> Result<Vec<Comment>> {
        let mut sql = format!("SELECT * FROM comments WHERE {column} = ? AND archivedAt IS NULL");
        let mut args: Vec<Value> = vec![id.to_string().into()];
        if let Some(kind) = kind {
            sql += " AND kind = ?";
            args.push(kind.as_str().to_string().into());
        }
        sql += " ORDER BY createdAt, rowid";
        self.read(|db| query(db, &sql, params_from_iter(args), Comment::from_row))
    }
}

pub(crate) fn fetch_comment(db: &Connection, id: &str) -> Result<Comment> {
    query_one(
        db,
        "SELECT * FROM comments WHERE id = ?",
        [id],
        Comment::from_row,
    )?
    .ok_or_else(|| StoreError::not_found(format!("Comment {id} not found")))
}

// MARK: - Labelit

impl Store {
    /// Luo labelin. Nimi on uniikki kirjainkoosta välittämättä.
    pub fn create_label(&self, name: &str, color: &str, actor: Actor) -> Result<Label> {
        let name = non_empty(name, "Label name")?;
        self.write(|db| {
            if let Some(existing) = query_one::<String, _>(
                db,
                "SELECT name FROM labels WHERE name = ? COLLATE NOCASE",
                [&name],
                |r| r.get(0),
            )? {
                return Err(StoreError::invalid(format!(
                    "Label {existing} already exists"
                )));
            }
            let id = new_id();
            db.execute(
                "INSERT INTO labels (id, name, color, createdAt) VALUES (?, ?, ?, ?)",
                params![id, name, color, now_iso()],
            )?;
            log_activity(db, actor, "label", &id, &format!("created label {name}"))?;
            query_one(
                db,
                "SELECT * FROM labels WHERE id = ?",
                [&id],
                Label::from_row,
            )?
            .ok_or_else(|| StoreError::not_found(format!("Label {id} not found")))
        })
    }

    /// Kaikki labelit nimen mukaan.
    pub fn labels(&self) -> Result<Vec<Label>> {
        self.read(all_labels)
    }
}

pub(crate) fn all_labels(db: &Connection) -> Result<Vec<Label>> {
    query(
        db,
        "SELECT * FROM labels ORDER BY name COLLATE NOCASE",
        [],
        Label::from_row,
    )
}

// MARK: - Cyclet

impl Store {
    /// Luo cyclen. Päivät muodossa `YYYY-MM-DD`, molemmat mukaan lukien.
    pub fn create_cycle(
        &self,
        name: &str,
        starts_on: &str,
        ends_on: &str,
        actor: Actor,
    ) -> Result<Cycle> {
        let name = non_empty(name, "Cycle name")?;
        let start = validated_day(starts_on, "Start date")?;
        let end = validated_day(ends_on, "End date")?;
        if start > end {
            return Err(StoreError::invalid(format!(
                "Cycle end date {end} is before start date {start}"
            )));
        }
        self.write(|db| {
            let id = new_id();
            db.execute(
                "INSERT INTO cycles (id, name, startsOn, endsOn, createdAt) VALUES (?, ?, ?, ?, ?)",
                params![id, name, start, end, now_iso()],
            )?;
            log_activity(
                db,
                actor,
                "cycle",
                &id,
                &format!("created cycle {name} ({start} – {end})"),
            )?;
            query_one(
                db,
                "SELECT * FROM cycles WHERE id = ?",
                [&id],
                Cycle::from_row,
            )?
            .ok_or_else(|| StoreError::not_found(format!("Cycle {id} not found")))
        })
    }

    /// Kaikki cyclet alkupäivän mukaan.
    pub fn cycles(&self) -> Result<Vec<Cycle>> {
        self.read(all_cycles)
    }

    /// Cycle, jonka aikaväliin tämä päivä (paikallinen) osuu.
    pub fn current_cycle(&self) -> Result<Option<Cycle>> {
        self.cycle_on(today())
    }

    /// Cycle, jonka aikaväliin `day` osuu. Päällekkäisistä aikaisimmin alkanut.
    pub fn cycle_on(&self, day: NaiveDate) -> Result<Option<Cycle>> {
        let day = day_string(day);
        self.read(|db| {
            query_one(
                db,
                "SELECT * FROM cycles WHERE startsOn <= ? AND endsOn >= ? ORDER BY startsOn LIMIT 1",
                [&day, &day],
                Cycle::from_row,
            )
        })
    }
}

pub(crate) fn all_cycles(db: &Connection) -> Result<Vec<Cycle>> {
    query(
        db,
        "SELECT * FROM cycles ORDER BY startsOn, createdAt",
        [],
        Cycle::from_row,
    )
}

// MARK: - Dokumentit

impl Store {
    /// Luo (`id == None`) tai päivittää dokumentin. Uusi dokumentti tarvitsee alueen tai projektin;
    /// pelkällä projektilla alue täydennetään projektista. Päivityksessä `None`-vanhemmat säilyvät;
    /// pelkkä `area_id` säilyttää projektin, jos alue ei muutu, ja muuten irrottaa dokumentin projektista.
    pub fn save_doc(
        &self,
        id: Option<&str>,
        area_id: Option<&str>,
        project_id: Option<&str>,
        title: &str,
        body: &str,
        actor: Actor,
    ) -> Result<Doc> {
        let title = title.trim().to_string();
        self.write(|db| {
            let now = now_iso();
            let mut area_id = area_id.map(str::to_string);
            if let Some(project_id) = project_id {
                let project = fetch_project(db, project_id)?;
                if area_id.as_ref().is_some_and(|a| *a != project.area_id) {
                    return Err(StoreError::invalid(format!(
                        "Project {} belongs to a different area than the document",
                        project.name
                    )));
                }
                area_id = Some(project.area_id);
            } else if let Some(area_id) = &area_id {
                fetch_area(db, area_id)?;
            }

            if let Some(id) = id {
                let mut doc = fetch_doc(db, id)?;
                if project_id.is_some() {
                    doc.area_id = area_id;
                    doc.project_id = project_id.map(str::to_string);
                } else if let Some(area_id) = area_id.filter(|a| Some(a) != doc.area_id.as_ref()) {
                    doc.area_id = Some(area_id);
                    doc.project_id = None;
                }
                doc.title = title.clone();
                doc.body = body.to_string();
                doc.updated_at = now.clone();
                db.execute(
                    "UPDATE docs SET areaId = ?, projectId = ?, title = ?, body = ?, updatedAt = ? WHERE id = ?",
                    params![doc.area_id, doc.project_id, title, body, now, id],
                )?;
                log_activity(db, actor, "doc", id, &format!("updated document {}", doc_title(&title)))?;
                return Ok(doc);
            }

            if area_id.is_none() {
                return Err(StoreError::invalid("A document needs an area or a project"));
            }
            let new = new_id();
            db.execute(
                "INSERT INTO docs (id, areaId, projectId, title, body, createdAt, updatedAt) VALUES (?, ?, ?, ?, ?, ?, ?)",
                params![new, area_id, project_id, title, body, now, now],
            )?;
            log_activity(db, actor, "doc", &new, &format!("created document {}", doc_title(&title)))?;
            fetch_doc(db, &new)
        })
    }

    /// Arkistoi dokumentin.
    pub fn archive_doc(&self, id: &str, actor: Actor) -> Result<()> {
        self.write(|db| {
            let doc = fetch_doc(db, id)?;
            if doc.archived_at.is_some() {
                return Ok(());
            }
            let now = now_iso();
            db.execute(
                "UPDATE docs SET archivedAt = ?, updatedAt = ? WHERE id = ?",
                params![now, now, id],
            )?;
            log_activity(
                db,
                actor,
                "doc",
                id,
                &format!("archived document {}", doc_title(&doc.title)),
            )
        })
    }

    /// Arkistoimattomat dokumentit, uusin muutos ensin. Alueen haku sisältää myös
    /// alueen projektien dokumentit; molemmat `None` = kaikki.
    pub fn docs(&self, area_id: Option<&str>, project_id: Option<&str>) -> Result<Vec<Doc>> {
        let mut sql = "SELECT * FROM docs WHERE archivedAt IS NULL".to_string();
        let mut args: Vec<Value> = Vec::new();
        if let Some(area_id) = area_id {
            sql += " AND areaId = ?";
            args.push(area_id.to_string().into());
        }
        if let Some(project_id) = project_id {
            sql += " AND projectId = ?";
            args.push(project_id.to_string().into());
        }
        sql += " ORDER BY updatedAt DESC, rowid DESC";
        self.read(|db| query(db, &sql, params_from_iter(args), Doc::from_row))
    }

    pub fn doc(&self, id: &str) -> Result<Doc> {
        self.read(|db| fetch_doc(db, id))
    }
}

pub(crate) fn fetch_doc(db: &Connection, id: &str) -> Result<Doc> {
    query_one(db, "SELECT * FROM docs WHERE id = ?", [id], Doc::from_row)?
        .ok_or_else(|| StoreError::not_found(format!("Document {id} not found")))
}

fn doc_title(title: &str) -> &str {
    if title.is_empty() {
        "(untitled)"
    } else {
        title
    }
}
