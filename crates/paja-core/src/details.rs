use std::collections::HashMap;

use serde::Serialize;

use crate::areas::fetch_area;
use crate::issues::fetch_issue;
use crate::misc::{all_cycles, all_labels};
use crate::models::{
    Area, Comment, CommentKind, Cycle, Doc, Issue, IssueStatus, Label, Project, Result, StoreError,
};
use crate::projects::fetch_project;
use crate::queries::{issue_nodes, tree, ActivityItem, IssueGroup, IssueNode, IssueTab};
use crate::store::{query, query_one, Store};
use crate::text::compare_names;

/// Projektinäkymän data yhdellä lukukerralla.
#[derive(Clone, Debug, PartialEq, Eq, Serialize)]
#[serde(rename_all = "camelCase")]
pub struct ProjectDetail {
    pub project: Project,
    pub area: Area,
    /// Projektin arkistoimattomat issuet tilan mukaan ryhmiteltynä, alaissuet yläissuen alla.
    pub issue_groups: Vec<IssueGroup>,
    /// Valmiit issuet.
    pub done: i64,
    /// Issuet ilman peruttuja.
    pub total: i64,
    /// Päätöskommentit, uusin ensin.
    pub decisions: Vec<Comment>,
    /// Kaikki projektin kommentit vanhimmasta uusimpaan.
    pub comments: Vec<Comment>,
    /// Projektin dokumentit, uusin muutos ensin.
    pub docs: Vec<Doc>,
}

/// Issuenäkymän data yhdellä lukukerralla, ominaisuusvalikoiden vaihtoehdot mukaan lukien.
#[derive(Clone, Debug, PartialEq, Eq, Serialize)]
#[serde(rename_all = "camelCase")]
pub struct IssueDetail {
    /// Issue labeleineen sekä projektin ja cyclen nimineen.
    pub node: IssueNode,
    pub area: Area,
    pub parent: Option<Issue>,
    /// Suorat arkistoimattomat alaissuet näyttöjärjestyksessä.
    pub children: Vec<IssueNode>,
    /// Arkistoimattomat kommentit vanhimmasta uusimpaan.
    pub comments: Vec<Comment>,
    /// Alueen arkistoimattomat projektit (projektivalikko).
    pub projects: Vec<Project>,
    /// Kaikki cyclet alkupäivän mukaan.
    pub cycles: Vec<Cycle>,
    /// Kaikki labelit nimen mukaan.
    pub labels: Vec<Label>,
}

/// Mihin aktiviteettirivi (Inbox) vie.
#[derive(Clone, Debug, PartialEq, Eq, Hash, Serialize)]
#[serde(tag = "kind", content = "id", rename_all = "camelCase")]
pub enum ActivityTarget {
    Issue(String),
    Project(String),
    Doc(String),
}

impl Store {
    /// Hakee projektin, sen alueen, issuet, päätökset ja dokumentit samassa lukutransaktiossa.
    pub fn project_detail(&self, id: &str) -> Result<ProjectDetail> {
        self.read(|db| {
            let project = fetch_project(db, id)?;
            let area = fetch_area(db, &project.area_id)
                .map_err(|_| StoreError::not_found(format!("Area of project {} not found", project.name)))?;
            let statuses = IssueTab::All.statuses();
            let nodes: Vec<IssueNode> = issue_nodes(db, Some(&project.area_id), statuses, None)?
                .into_iter()
                .filter(|n| n.issue.project_id.as_deref() == Some(id))
                .collect();
            let done = nodes.iter().filter(|n| n.issue.status == IssueStatus::Done).count() as i64;
            let total = nodes.iter().filter(|n| n.issue.status != IssueStatus::Canceled).count() as i64;
            let comments = query(
                db,
                "SELECT * FROM comments WHERE projectId = ? AND archivedAt IS NULL ORDER BY createdAt, rowid",
                [id],
                Comment::from_row,
            )?;
            let mut decisions: Vec<Comment> =
                comments.iter().filter(|c| c.kind == CommentKind::Decision).cloned().collect();
            decisions.reverse();
            let docs = query(
                db,
                "SELECT * FROM docs WHERE projectId = ? AND archivedAt IS NULL ORDER BY updatedAt DESC, rowid DESC",
                [id],
                Doc::from_row,
            )?;
            Ok(ProjectDetail {
                project,
                area,
                issue_groups: tree(nodes, statuses),
                done,
                total,
                decisions,
                comments,
                docs,
            })
        })
    }

    /// Hakee issuen, sen alueen, yläissuen, alaissuet, kommentit ja valikoiden vaihtoehdot.
    pub fn issue_detail(&self, id: &str) -> Result<IssueDetail> {
        self.read(|db| {
            let issue = fetch_issue(db, id)?;
            let area = fetch_area(db, &issue.area_id)?;
            let parent = issue.parent_id.as_deref().map(|p| fetch_issue(db, p)).transpose()?;
            let labels = all_labels(db)?;
            let labels_by_id: HashMap<&str, &Label> = labels.iter().map(|l| (l.id.as_str(), l)).collect();
            let projects = query(
                db,
                "SELECT * FROM projects WHERE archivedAt IS NULL AND areaId = ? ORDER BY sortOrder, createdAt",
                [&issue.area_id],
                Project::from_row,
            )?;
            let cycles = all_cycles(db)?;
            // Projektin nimi haetaan erikseen, koska issue voi viitata arkistoituun projektiin.
            let project_name = match &issue.project_id {
                Some(pid) => query_one(db, "SELECT name FROM projects WHERE id = ?", [pid], |r| r.get(0))?,
                None => None,
            };
            let mut node_labels: Vec<Label> =
                issue.label_ids.iter().filter_map(|l| labels_by_id.get(l.as_str()).map(|l| (*l).clone())).collect();
            node_labels.sort_by(|a, b| compare_names(&a.name, &b.name));
            let node = IssueNode {
                area_key: issue.area_key.clone(),
                project_name,
                cycle_name: issue
                    .cycle_id
                    .as_ref()
                    .and_then(|cid| cycles.iter().find(|c| c.id == *cid).map(|c| c.name.clone())),
                labels: node_labels,
                children: Vec::new(),
                issue,
            };
            let children = issue_nodes(db, Some(&node.issue.area_id), IssueTab::All.statuses(), None)?
                .into_iter()
                .filter(|n| n.issue.parent_id.as_deref() == Some(id))
                .collect();
            let comments = query(
                db,
                "SELECT * FROM comments WHERE issueId = ? AND archivedAt IS NULL ORDER BY createdAt, rowid",
                [id],
                Comment::from_row,
            )?;
            Ok(IssueDetail { node, area, parent, children, comments, projects, cycles, labels })
        })
    }

    /// Aktiviteettirivin kohde: issue, projekti tai dokumentti. Kommentista palautetaan
    /// kommentoitu kohde. `None`, jos kohdetta ei voi avata (esim. alue tai cycle).
    pub fn activity_target(&self, item: &ActivityItem) -> Result<Option<ActivityTarget>> {
        match item.entity_type.as_str() {
            "issue" => Ok(Some(ActivityTarget::Issue(item.entity_id.clone()))),
            "project" | "brief" => Ok(Some(ActivityTarget::Project(item.entity_id.clone()))),
            "doc" => Ok(Some(ActivityTarget::Doc(item.entity_id.clone()))),
            "comment" => self.read(|db| {
                let row = query_one(
                    db,
                    "SELECT issueId, projectId FROM comments WHERE id = ?",
                    [&item.entity_id],
                    |r| {
                        Ok((
                            r.get::<_, Option<String>>(0)?,
                            r.get::<_, Option<String>>(1)?,
                        ))
                    },
                )?;
                Ok(match row {
                    Some((Some(issue), _)) => Some(ActivityTarget::Issue(issue)),
                    Some((None, Some(project))) => Some(ActivityTarget::Project(project)),
                    _ => None,
                })
            }),
            _ => Ok(None),
        }
    }
}
