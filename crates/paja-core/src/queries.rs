use std::cmp::Ordering;
use std::collections::{HashMap, HashSet};

use chrono::{DateTime, Utc};
use rusqlite::types::Value;
use rusqlite::{params, params_from_iter, Connection};
use serde::{Deserialize, Serialize};

use crate::activity_summary::english_summary;
use crate::areas::fetch_area;
use crate::brief::Brief;
use crate::issues::ISSUE_SELECT;
use crate::misc::all_labels;
use crate::models::{
    Actor, Area, Comment, Cycle, Issue, IssueStatus, Label, Project, ProjectStatus, Result,
};
use crate::store::{count, iso_string, now_iso, placeholders, query, Store};
use crate::text::{compare_names, contains_folded, fold};

/// Issue-listan välilehti.
#[derive(Clone, Copy, Debug, PartialEq, Eq, Hash, Serialize, Deserialize)]
#[serde(rename_all = "camelCase")]
pub enum IssueTab {
    /// Todo, In Progress ja In Review.
    Active,
    Backlog,
    /// Kaikki arkistoimattomat.
    All,
}

impl IssueTab {
    /// Tilat näyttöjärjestyksessä.
    pub fn statuses(self) -> &'static [IssueStatus] {
        use IssueStatus::*;
        match self {
            IssueTab::Active => &[InProgress, InReview, Todo],
            IssueTab::Backlog => &[Backlog],
            IssueTab::All => &[InProgress, InReview, Todo, Backlog, Done, Canceled],
        }
    }
}

/// Issue näyttöä varten: alueen tunnus, projektin ja cyclen nimet, labelit ja alaissuet.
#[derive(Clone, Debug, PartialEq, Eq, Serialize)]
#[serde(rename_all = "camelCase")]
pub struct IssueNode {
    pub issue: Issue,
    pub area_key: String,
    pub project_name: Option<String>,
    pub cycle_name: Option<String>,
    pub labels: Vec<Label>,
    pub children: Vec<IssueNode>,
}

/// Yhden tilan issuet.
#[derive(Clone, Debug, PartialEq, Eq, Serialize)]
#[serde(rename_all = "camelCase")]
pub struct IssueGroup {
    pub status: IssueStatus,
    pub issues: Vec<IssueNode>,
}

#[derive(Clone, Debug, PartialEq, Eq, Serialize)]
#[serde(rename_all = "camelCase")]
pub struct ProjectRow {
    pub project: Project,
    pub area_name: String,
    pub area_key: String,
    /// Valmiit (arkistoimattomat) issuet.
    pub done: i64,
    /// Arkistoimattomat issuet ilman peruttuja.
    pub total: i64,
}

#[derive(Clone, Copy, Debug, PartialEq, Eq, Serialize)]
pub struct Readiness {
    pub filled: usize,
    pub total: usize,
}

#[derive(Clone, Debug, PartialEq, Eq, Serialize)]
#[serde(rename_all = "camelCase")]
pub struct ShapingRow {
    pub project: Project,
    pub area_name: String,
    /// Täytetyt vakio-osiot / kaikki vakio-osiot.
    pub readiness: Readiness,
}

/// Aktiviteettirivi (Inbox).
#[derive(Clone, Debug, PartialEq, Eq, Serialize)]
#[serde(rename_all = "camelCase")]
pub struct ActivityItem {
    pub id: String,
    pub actor: Actor,
    pub entity_type: String,
    pub entity_id: String,
    pub summary: String,
    /// Rivi englanniksi näyttöä varten (vanhat suomenkieliset rivit käännettynä).
    pub display_summary: String,
    pub created_at: String,
    pub read_at: Option<String>,
}

impl ActivityItem {
    fn from_row(row: &rusqlite::Row) -> rusqlite::Result<Self> {
        let summary: String = row.get("summary")?;
        let entity_type: String = row.get("entityType")?;
        Ok(ActivityItem {
            id: row.get("id")?,
            actor: Actor::parse(&row.get::<_, String>("actor")?).unwrap_or(Actor::Sami),
            display_summary: english_summary(&summary, &entity_type),
            entity_type,
            entity_id: row.get("entityId")?,
            summary,
            created_at: row.get("createdAt")?,
            read_at: row.get("readAt")?,
        })
    }
}

#[derive(Clone, Copy, Debug, PartialEq, Eq, Hash, Serialize)]
#[serde(rename_all = "camelCase")]
pub enum SearchKind {
    Issue,
    Project,
}

#[derive(Clone, Debug, PartialEq, Eq, Serialize)]
#[serde(rename_all = "camelCase")]
pub struct SearchHit {
    pub kind: SearchKind,
    pub id: String,
    pub title: String,
    /// Issuelle tunniste (esim. "SISU-12"), projektille alueen nimi.
    pub subtitle: String,
}

#[derive(Clone, Debug, PartialEq, Eq, Serialize)]
#[serde(rename_all = "camelCase")]
pub struct AreaOverview {
    pub area: Area,
    /// Käynnissä olevat projektit.
    pub active_projects: Vec<ProjectRow>,
    /// Aktiiviset issuet (ilman alaissuepuuta), enintään 15.
    pub active_issues: Vec<IssueNode>,
    /// Viimeisimmät päätökset uusin ensin, enintään 5.
    pub recent_decisions: Vec<Comment>,
}

/// Sivupalkin data yhtenä tilannekuvana.
#[derive(Clone, Debug, PartialEq, Eq, Serialize)]
#[serde(rename_all = "camelCase")]
pub struct SidebarSnapshot {
    pub areas: Vec<Area>,
    pub unread_inbox: i64,
    pub my_issues_count: i64,
    pub shaping_count: i64,
    pub current_cycle: Option<Cycle>,
}

// MARK: - Issue-listat

impl Store {
    /// Kaikkien alueiden issuet välilehden mukaan, ryhmiteltynä tilan mukaan.
    pub fn my_issues(&self, tab: IssueTab) -> Result<Vec<IssueGroup>> {
        self.read(|db| issue_groups(db, None, tab))
    }

    /// Yhden alueen issuet välilehden mukaan.
    pub fn area_issues(&self, area_id: &str, tab: IssueTab) -> Result<Vec<IssueGroup>> {
        self.read(|db| issue_groups(db, Some(area_id), tab))
    }

    /// Välilehden issueiden määrä yhdellä COUNT-kyselyllä.
    pub fn issue_count(&self, area_id: Option<&str>, tab: IssueTab) -> Result<i64> {
        self.read(|db| issue_count(db, area_id, tab))
    }

    /// Sivupalkin data yhdellä lukukerralla.
    pub fn sidebar(&self) -> Result<SidebarSnapshot> {
        let current = self.current_cycle()?;
        self.read(|db| {
            Ok(SidebarSnapshot {
                areas: query(
                    db,
                    "SELECT * FROM areas WHERE archivedAt IS NULL ORDER BY sortOrder, createdAt",
                    [],
                    Area::from_row,
                )?,
                unread_inbox: count(
                    db,
                    "SELECT COUNT(*) FROM activity WHERE actor = 'claude' AND readAt IS NULL",
                    [],
                )?,
                my_issues_count: issue_count(db, None, IssueTab::Active)?,
                shaping_count: project_rows(
                    db,
                    None,
                    Some(&[ProjectStatus::Shaping, ProjectStatus::Shaped]),
                )?
                .len() as i64,
                current_cycle: current,
            })
        })
    }
}

fn issue_count(db: &Connection, area_id: Option<&str>, tab: IssueTab) -> Result<i64> {
    let statuses = tab.statuses();
    let mut sql = format!(
        "SELECT COUNT(*) FROM issues WHERE archivedAt IS NULL AND status IN ({})",
        placeholders(statuses.len())
    );
    let mut args: Vec<Value> = statuses
        .iter()
        .map(|s| s.as_str().to_string().into())
        .collect();
    if let Some(area_id) = area_id {
        sql += " AND areaId = ?";
        args.push(area_id.to_string().into());
    }
    count(db, &sql, params_from_iter(args))
}

/// Prioriteetti nousevasti (0 = ei prioriteettia viimeisenä), sitten `updatedAt` laskevasti.
pub(crate) fn display_order(a: &Issue, b: &Issue) -> Ordering {
    a.priority
        .rank()
        .cmp(&b.priority.rank())
        .then_with(|| b.updated_at.cmp(&a.updated_at))
        .then_with(|| b.number.cmp(&a.number))
}

/// Hakee issuet tiloilla ja rakentaa niistä solmut. Kolme apukyselyä koko listalle.
pub(crate) fn issue_nodes(
    db: &Connection,
    area_id: Option<&str>,
    statuses: &[IssueStatus],
    limit: Option<usize>,
) -> Result<Vec<IssueNode>> {
    if statuses.is_empty() {
        return Ok(Vec::new());
    }
    let mut sql = format!(
        "{ISSUE_SELECT} WHERE i.archivedAt IS NULL AND i.status IN ({})",
        placeholders(statuses.len())
    );
    let mut args: Vec<Value> = statuses
        .iter()
        .map(|s| s.as_str().to_string().into())
        .collect();
    if let Some(area_id) = area_id {
        sql += " AND i.areaId = ?";
        args.push(area_id.to_string().into());
    }
    let mut issues = query(db, &sql, params_from_iter(args), Issue::from_row)?;
    let rank: HashMap<IssueStatus, usize> =
        statuses.iter().enumerate().map(|(i, s)| (*s, i)).collect();
    issues.sort_by(|a, b| {
        rank[&a.status]
            .cmp(&rank[&b.status])
            .then_with(|| display_order(a, b))
    });
    if let Some(limit) = limit {
        issues.truncate(limit);
    }
    nodes_for(db, issues)
}

/// Solmut annetuille issueille (projektin ja cyclen nimet, labelit).
pub(crate) fn nodes_for(db: &Connection, issues: Vec<Issue>) -> Result<Vec<IssueNode>> {
    let project_names = names(db, "SELECT id, name FROM projects")?;
    let cycle_names = names(db, "SELECT id, name FROM cycles")?;
    let labels: HashMap<String, Label> = all_labels(db)?
        .into_iter()
        .map(|l| (l.id.clone(), l))
        .collect();
    Ok(issues
        .into_iter()
        .map(|issue| {
            let mut node_labels: Vec<Label> = issue
                .label_ids
                .iter()
                .filter_map(|id| labels.get(id).cloned())
                .collect();
            node_labels.sort_by(|a, b| compare_names(&a.name, &b.name));
            IssueNode {
                area_key: issue.area_key.clone(),
                project_name: issue
                    .project_id
                    .as_ref()
                    .and_then(|id| project_names.get(id).cloned()),
                cycle_name: issue
                    .cycle_id
                    .as_ref()
                    .and_then(|id| cycle_names.get(id).cloned()),
                labels: node_labels,
                children: Vec::new(),
                issue,
            }
        })
        .collect())
}

fn names(db: &Connection, sql: &str) -> Result<HashMap<String, String>> {
    Ok(query(db, sql, [], |r| {
        Ok((r.get::<_, String>(0)?, r.get::<_, String>(1)?))
    })?
    .into_iter()
    .collect())
}

fn issue_groups(db: &Connection, area_id: Option<&str>, tab: IssueTab) -> Result<Vec<IssueGroup>> {
    let nodes = issue_nodes(db, area_id, tab.statuses(), None)?;
    Ok(tree(nodes, tab.statuses()))
}

/// Näyttöjärjestyksessä olevat solmut puuksi ja tilaryhmiin. Issue, jonka yläissue on
/// samalla listalla, sijoitetaan sen alle; muuten se näkyy oman tilansa ryhmässä ylimmällä tasolla.
pub(crate) fn tree(nodes: Vec<IssueNode>, statuses: &[IssueStatus]) -> Vec<IssueGroup> {
    let present: HashSet<String> = nodes.iter().map(|n| n.issue.id.clone()).collect();
    let mut children_of: HashMap<String, Vec<IssueNode>> = HashMap::new();
    let mut roots: Vec<IssueNode> = Vec::new();
    for node in nodes {
        match node.issue.parent_id.clone().filter(|p| present.contains(p)) {
            Some(parent) => children_of.entry(parent).or_default().push(node),
            None => roots.push(node),
        }
    }
    fn attach(
        mut node: IssueNode,
        children_of: &HashMap<String, Vec<IssueNode>>,
        visited: &HashSet<String>,
    ) -> IssueNode {
        let mut visited = visited.clone();
        visited.insert(node.issue.id.clone());
        node.children = children_of
            .get(&node.issue.id)
            .map(|kids| {
                kids.iter()
                    .filter(|k| !visited.contains(&k.issue.id))
                    .map(|k| attach(k.clone(), children_of, &visited))
                    .collect()
            })
            .unwrap_or_default();
        node
    }
    let tree: Vec<IssueNode> = roots
        .into_iter()
        .map(|r| attach(r, &children_of, &HashSet::new()))
        .collect();
    statuses
        .iter()
        .filter_map(|status| {
            let issues: Vec<IssueNode> = tree
                .iter()
                .filter(|n| n.issue.status == *status)
                .cloned()
                .collect();
            (!issues.is_empty()).then_some(IssueGroup {
                status: *status,
                issues,
            })
        })
        .collect()
}

// MARK: - Projektit ja Shaping

impl Store {
    /// Arkistoimattomat projektit edistymisineen; `area_id == None` = kaikki alueet.
    pub fn project_rows(&self, area_id: Option<&str>) -> Result<Vec<ProjectRow>> {
        self.read(|db| project_rows(db, area_id, None))
    }

    /// Shaping- ja Shaped-tilan projektit briefin valmiuden kanssa.
    pub fn shaping_rows(&self) -> Result<Vec<ShapingRow>> {
        self.read(|db| {
            Ok(project_rows(
                db,
                None,
                Some(&[ProjectStatus::Shaping, ProjectStatus::Shaped]),
            )?
            .into_iter()
            .map(|row| {
                let (filled, total) = Brief::readiness(&row.project.brief);
                ShapingRow {
                    project: row.project,
                    area_name: row.area_name,
                    readiness: Readiness { filled, total },
                }
            })
            .collect())
        })
    }
}

pub(crate) fn project_rows(
    db: &Connection,
    area_id: Option<&str>,
    statuses: Option<&[ProjectStatus]>,
) -> Result<Vec<ProjectRow>> {
    let mut sql = "
        SELECT p.*, a.name AS areaName, a.key AS areaKey,
               (SELECT COUNT(*) FROM issues AS i
                 WHERE i.projectId = p.id AND i.archivedAt IS NULL AND i.status = 'done') AS doneCount,
               (SELECT COUNT(*) FROM issues AS i
                 WHERE i.projectId = p.id AND i.archivedAt IS NULL AND i.status <> 'canceled') AS totalCount
        FROM projects AS p JOIN areas AS a ON a.id = p.areaId
        WHERE p.archivedAt IS NULL"
        .to_string();
    let mut args: Vec<Value> = Vec::new();
    if let Some(area_id) = area_id {
        sql += " AND p.areaId = ?";
        args.push(area_id.to_string().into());
    }
    if let Some(statuses) = statuses {
        sql += &format!(" AND p.status IN ({})", placeholders(statuses.len()));
        args.extend(statuses.iter().map(|s| Value::from(s.as_str().to_string())));
    }
    sql += " ORDER BY a.sortOrder, p.sortOrder, p.createdAt";
    query(db, &sql, params_from_iter(args), |r| {
        Ok(ProjectRow {
            project: Project::from_row(r)?,
            area_name: r.get("areaName")?,
            area_key: r.get("areaKey")?,
            done: r.get("doneCount")?,
            total: r.get("totalCount")?,
        })
    })
}

// MARK: - Inbox

impl Store {
    /// Clauden tekemät muutokset hetkestä `since` alkaen, uusin ensin.
    pub fn inbox(&self, since: DateTime<Utc>) -> Result<Vec<ActivityItem>> {
        self.read(|db| {
            query(
                db,
                "SELECT * FROM activity WHERE actor = 'claude' AND createdAt >= ? ORDER BY createdAt DESC, rowid DESC",
                [iso_string(since)],
                ActivityItem::from_row,
            )
        })
    }

    /// Lukemattomien Clauden muutosten määrä.
    pub fn unread_inbox_count(&self) -> Result<i64> {
        self.read(|db| {
            count(
                db,
                "SELECT COUNT(*) FROM activity WHERE actor = 'claude' AND readAt IS NULL",
                [],
            )
        })
    }

    /// Merkitsee kaikki Clauden muutokset luetuiksi. Ei kirjaa aktiviteettia.
    pub fn mark_inbox_read(&self) -> Result<()> {
        self.write(|db| {
            db.execute(
                "UPDATE activity SET readAt = ? WHERE actor = 'claude' AND readAt IS NULL",
                [now_iso()],
            )?;
            Ok(())
        })
    }

    /// Yhden kohteen (issue, projekti, …) muutoshistoria, uusin ensin.
    pub fn activity_for(
        &self,
        entity_type: &str,
        entity_id: &str,
        limit: usize,
    ) -> Result<Vec<ActivityItem>> {
        self.read(|db| {
            query(
                db,
                "SELECT * FROM activity WHERE entityType = ? AND entityId = ? ORDER BY createdAt DESC, rowid DESC LIMIT ?",
                params![entity_type, entity_id, limit as i64],
                ActivityItem::from_row,
            )
        })
    }
}

// MARK: - Haku

impl Store {
    /// Hakee issueiden otsikoista ja kuvauksista sekä projektien nimistä ja briefeistä.
    /// Vertailu kirjainkoosta ja diakriiteistä välittämättä. Otsikko-osumat ennen tekstiosumia;
    /// issuet ennen projekteja.
    pub fn search(&self, text: &str, limit: usize) -> Result<Vec<SearchHit>> {
        let needle = fold(text.trim());
        if needle.is_empty() || limit == 0 {
            return Ok(Vec::new());
        }
        self.read(|db| {
            let mut title_hits = Vec::new();
            let mut body_hits = Vec::new();
            let issues = query(
                db,
                "SELECT i.id, a.key, i.number, i.title, i.description
                 FROM issues AS i JOIN areas AS a ON a.id = i.areaId
                 WHERE i.archivedAt IS NULL ORDER BY i.updatedAt DESC",
                [],
                |r| {
                    Ok((
                        r.get::<_, String>(0)?,
                        r.get::<_, String>(1)?,
                        r.get::<_, i64>(2)?,
                        r.get::<_, String>(3)?,
                        r.get::<_, Option<String>>(4)?.unwrap_or_default(),
                    ))
                },
            )?;
            for (id, key, number, title, description) in issues {
                let in_title = contains_folded(&title, &needle);
                let hit = SearchHit { kind: SearchKind::Issue, id, title, subtitle: format!("{key}-{number}") };
                if in_title {
                    title_hits.push(hit);
                } else if contains_folded(&description, &needle) {
                    body_hits.push(hit);
                }
            }
            let projects = query(
                db,
                "SELECT p.id, p.name, p.brief, a.name FROM projects AS p JOIN areas AS a ON a.id = p.areaId
                 WHERE p.archivedAt IS NULL ORDER BY p.updatedAt DESC",
                [],
                |r| {
                    Ok((
                        r.get::<_, String>(0)?,
                        r.get::<_, String>(1)?,
                        r.get::<_, String>(2)?,
                        r.get::<_, String>(3)?,
                    ))
                },
            )?;
            for (id, name, brief, area_name) in projects {
                let in_title = contains_folded(&name, &needle);
                let hit = SearchHit { kind: SearchKind::Project, id, title: name, subtitle: area_name };
                if in_title {
                    title_hits.push(hit);
                } else if contains_folded(&brief, &needle) {
                    body_hits.push(hit);
                }
            }
            title_hits.extend(body_hits);
            title_hits.truncate(limit);
            Ok(title_hits)
        })
    }
}

// MARK: - Alueen yleiskatsaus

pub const OVERVIEW_ISSUE_LIMIT: usize = 15;
pub const OVERVIEW_DECISION_LIMIT: i64 = 5;

impl Store {
    /// Käynnissä olevat projektit, aktiiviset issuet (enintään 15) ja viimeisimmät päätökset (enintään 5).
    pub fn area_overview(&self, area_id: &str) -> Result<AreaOverview> {
        self.read(|db| {
            let area = fetch_area(db, area_id)?;
            let active_projects = project_rows(db, Some(area_id), Some(&[ProjectStatus::InProgress]))?;
            let active_issues =
                issue_nodes(db, Some(area_id), IssueTab::Active.statuses(), Some(OVERVIEW_ISSUE_LIMIT))?;
            let recent_decisions = query(
                db,
                "SELECT c.* FROM comments AS c
                 LEFT JOIN issues AS i ON i.id = c.issueId
                 LEFT JOIN projects AS p ON p.id = c.projectId
                 WHERE c.kind = 'decision' AND c.archivedAt IS NULL AND (i.areaId = ? OR p.areaId = ?)
                 ORDER BY c.createdAt DESC, c.rowid DESC LIMIT ?",
                params![area_id, area_id, OVERVIEW_DECISION_LIMIT],
                Comment::from_row,
            )?;
            Ok(AreaOverview { area, active_projects, active_issues, recent_decisions })
        })
    }
}

// MARK: - Cyclet

/// Cycle-näkymän osio: cyclen issuet tilan mukaan ryhmiteltynä ja eteneminen.
#[derive(Clone, Debug, PartialEq, Eq, Serialize)]
#[serde(rename_all = "camelCase")]
pub struct CycleSection {
    pub cycle: Cycle,
    pub is_current: bool,
    pub groups: Vec<IssueGroup>,
    /// Valmiit issuet.
    pub done: i64,
    /// Issuet ilman peruttuja.
    pub total: i64,
}

impl Store {
    /// Nykyinen ja tulevat cyclet. Alaissue, jonka yläissue ei ole samassa cyclessä, näkyy
    /// ylimmällä tasolla.
    pub fn cycle_sections(&self) -> Result<Vec<CycleSection>> {
        let today = crate::store::day_string(crate::store::today());
        let current = self.current_cycle()?.map(|c| c.id);
        self.read(|db| {
            let cycles: Vec<Cycle> = crate::misc::all_cycles(db)?
                .into_iter()
                .filter(|c| c.ends_on >= today)
                .collect();
            if cycles.is_empty() {
                return Ok(Vec::new());
            }
            let statuses = IssueTab::All.statuses();
            let nodes = issue_nodes(db, None, statuses, None)?;
            Ok(cycles
                .into_iter()
                .map(|cycle| {
                    let picked: Vec<IssueNode> = nodes
                        .iter()
                        .filter(|n| n.issue.cycle_id.as_deref() == Some(cycle.id.as_str()))
                        .cloned()
                        .collect();
                    let done = picked
                        .iter()
                        .filter(|n| n.issue.status == IssueStatus::Done)
                        .count() as i64;
                    let total = picked
                        .iter()
                        .filter(|n| n.issue.status != IssueStatus::Canceled)
                        .count() as i64;
                    CycleSection {
                        is_current: current.as_deref() == Some(cycle.id.as_str()),
                        groups: tree(picked, statuses),
                        cycle,
                        done,
                        total,
                    }
                })
                .collect())
        })
    }
}
