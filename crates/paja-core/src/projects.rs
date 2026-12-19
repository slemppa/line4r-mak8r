use rusqlite::{params, Connection};

use crate::areas::fetch_area;
use crate::models::{Actor, Project, ProjectPatch, ProjectStatus, Result, StoreError};
use crate::store::{log_activity, new_id, now_iso, query, query_one, Store};
use crate::text::non_empty;

impl Store {
    /// Luo projektin. Ilman `brief`-arvoa brief on seitsemän osion pohja.
    #[allow(clippy::too_many_arguments)]
    pub fn create_project(
        &self,
        area_id: &str,
        name: &str,
        status: ProjectStatus,
        appetite: Option<&str>,
        target_date: Option<&str>,
        brief: Option<&str>,
        actor: Actor,
    ) -> Result<Project> {
        let name = non_empty(name, "Project name")?;
        self.write(|db| {
            let area = fetch_area(db, area_id)?;
            let (id, now) = (new_id(), now_iso());
            let order: i64 = db.query_row(
                "SELECT COALESCE(MAX(sortOrder), -1) + 1 FROM projects WHERE areaId = ?",
                [area_id],
                |r| r.get(0),
            )?;
            let brief = brief.map(str::to_string).unwrap_or_else(Project::brief_template);
            db.execute(
                "INSERT INTO projects (id, areaId, name, status, appetite, targetDate, brief, sortOrder, createdAt, updatedAt)
                 VALUES (?, ?, ?, ?, ?, ?, ?, ?, ?, ?)",
                params![id, area_id, name, status.as_str(), appetite, target_date, brief, order, now, now],
            )?;
            log_activity(db, actor, "project", &id, &format!("created project {name} in area {}", area.key))?;
            fetch_project(db, &id)
        })
    }

    pub fn update_project(&self, id: &str, patch: &ProjectPatch, actor: Actor) -> Result<Project> {
        let new_name = patch
            .name
            .as_deref()
            .map(|n| non_empty(n, "Project name"))
            .transpose()?;
        self.write(|db| {
            let mut project = fetch_project(db, id)?;
            let mut changes: Vec<String> = Vec::new();
            if let Some(new_name) = new_name.filter(|n| *n != project.name) {
                changes.push(format!("name: {} → {new_name}", project.name));
                project.name = new_name;
            }
            if let Some(status) = patch.status.filter(|s| *s != project.status) {
                changes.push(format!("status: {} → {}", project.status.title(), status.title()));
                project.status = status;
            }
            if let Some(appetite) = patch.appetite.clone().filter(|a| *a != project.appetite) {
                changes.push(format!("appetite: {}", appetite.as_deref().unwrap_or("–")));
                project.appetite = appetite;
            }
            if let Some(target) = patch.target_date.clone().filter(|t| *t != project.target_date) {
                changes.push(format!("target date: {}", target.as_deref().unwrap_or("–")));
                project.target_date = target;
            }
            if let Some(order) = patch.sort_order.filter(|o| *o != project.sort_order) {
                changes.push("order".into());
                project.sort_order = order;
            }
            if changes.is_empty() {
                return Ok(project);
            }
            project.updated_at = now_iso();
            db.execute(
                "UPDATE projects SET name = ?, status = ?, appetite = ?, targetDate = ?, sortOrder = ?, updatedAt = ?
                 WHERE id = ?",
                params![
                    project.name,
                    project.status.as_str(),
                    project.appetite,
                    project.target_date,
                    project.sort_order,
                    project.updated_at,
                    id
                ],
            )?;
            log_activity(db, actor, "project", id, &changes.join(", "))?;
            Ok(project)
        })
    }

    /// Korvaa projektin briefin.
    pub fn save_brief(&self, project_id: &str, markdown: &str, actor: Actor) -> Result<()> {
        self.write(|db| {
            let project = fetch_project(db, project_id)?;
            db.execute(
                "UPDATE projects SET brief = ?, updatedAt = ? WHERE id = ?",
                params![markdown, now_iso(), project_id],
            )?;
            log_activity(
                db,
                actor,
                "brief",
                project_id,
                &format!("updated the brief of project {}", project.name),
            )
        })
    }

    /// Arkistoi projektin. Issuet säilyttävät viittauksensa.
    pub fn archive_project(&self, id: &str, actor: Actor) -> Result<()> {
        self.write(|db| {
            let project = fetch_project(db, id)?;
            if project.archived_at.is_some() {
                return Ok(());
            }
            let now = now_iso();
            db.execute(
                "UPDATE projects SET archivedAt = ?, updatedAt = ? WHERE id = ?",
                params![now, now, id],
            )?;
            log_activity(
                db,
                actor,
                "project",
                id,
                &format!("archived project {}", project.name),
            )
        })
    }

    /// Arkistoimattomat projektit; `area_id == None` = kaikki alueet.
    pub fn projects(&self, area_id: Option<&str>) -> Result<Vec<Project>> {
        self.read(|db| match area_id {
            Some(area_id) => query(
                db,
                "SELECT * FROM projects WHERE archivedAt IS NULL AND areaId = ? ORDER BY sortOrder, createdAt",
                [area_id],
                Project::from_row,
            ),
            None => query(
                db,
                "SELECT * FROM projects WHERE archivedAt IS NULL ORDER BY sortOrder, createdAt",
                [],
                Project::from_row,
            ),
        })
    }

    pub fn project(&self, id: &str) -> Result<Project> {
        self.read(|db| fetch_project(db, id))
    }
}

pub(crate) fn fetch_project(db: &Connection, id: &str) -> Result<Project> {
    query_one(
        db,
        "SELECT * FROM projects WHERE id = ?",
        [id],
        Project::from_row,
    )?
    .ok_or_else(|| StoreError::not_found(format!("Project {id} not found")))
}
