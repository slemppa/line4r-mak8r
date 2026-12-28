use std::cmp::Ordering;
use std::collections::HashMap;

use paja_core::*;
use serde_json::{json, Map, Value};

use crate::json::{i, int_value, non_empty, obj, opt_s, s, serialize};

pub struct ToolDefinition {
    pub name: &'static str,
    pub description: String,
    pub input_schema: Value,
}

/// MCP-työkalut. Kaikki kirjoitukset tehdään tekijällä `Actor::Claude`. Palautus on tiivis
/// JSON-teksti; virheet palautetaan `StoreError`ina, jonka viesti näytetään Claudelle.
pub struct ToolRegistry {
    pub store: Store,
}

/// Issue-listojen oletusraja ja yläraja.
const DEFAULT_LIMIT: i64 = 50;
const MAX_LIMIT: i64 = 200;
/// Alueen oletusikoni (SF Symbol -nimi), jos ikonia ei ole asetettu.
const DEFAULT_AREA_ICON: &str = "square.grid.2x2";

type R<T> = std::result::Result<T, StoreError>;

impl ToolRegistry {
    pub fn new(store: Store) -> Self {
        ToolRegistry { store }
    }

    pub fn call(&self, name: &str, arguments: &Value) -> R<String> {
        let empty = Map::new();
        let values = match arguments {
            Value::Null => &empty,
            Value::Object(map) => map,
            _ => {
                return Err(StoreError::invalid(format!(
                    "Arguments of tool {name} must be a JSON object"
                )))
            }
        };
        let args = Args(values);
        let result = match name {
            "list_areas" => self.list_areas(),
            "get_area_overview" => self.area_overview(&args),
            "create_area" => self.create_area(&args),
            "update_area" => self.update_area(&args),
            "list_projects" => self.list_projects(&args),
            "get_project" => self.get_project(&args),
            "create_project" => self.create_project(&args),
            "update_project" => self.update_project(&args),
            "save_brief" => self.save_brief(&args),
            "list_issues" => self.list_issues(&args),
            "get_issue" => self.get_issue(&args),
            "create_issue" => self.create_issue(&args),
            "update_issue" => self.update_issue(&args),
            "archive_issue" => self.archive_issue(&args),
            "add_comment" => self.add_comment(&args),
            "list_labels" => self.list_labels(),
            "create_label" => self.create_label(&args),
            "list_cycles" => self.list_cycles(),
            "create_cycle" => self.create_cycle(&args),
            "search" => self.search(&args),
            _ => Err(StoreError::invalid(format!("Unknown tool: {name}"))),
        }?;
        Ok(serialize(&result))
    }

    // MARK: - Alueet

    fn list_areas(&self) -> R<Value> {
        let sidebar = self.store.sidebar()?;
        let open = self.open_issue_counts()?;
        Ok(Value::Array(
            sidebar
                .areas
                .iter()
                .map(|a| {
                    let active = self
                        .store
                        .project_rows(Some(&a.id))
                        .map(|rows| {
                            rows.iter()
                                .filter(|r| r.project.status == ProjectStatus::InProgress)
                                .count()
                        })
                        .unwrap_or(0);
                    obj([
                        ("key", s(&a.key)),
                        ("name", s(&a.name)),
                        ("icon", s(icon(&a.icon))),
                        ("openIssues", i(open.get(&a.id).copied().unwrap_or(0))),
                        ("activeProjects", i(active as i64)),
                    ])
                })
                .collect(),
        ))
    }

    fn open_issue_counts(&self) -> R<HashMap<String, i64>> {
        let mut counts = HashMap::new();
        for issue in self.store.issues(None, None)? {
            if !matches!(issue.status, IssueStatus::Done | IssueStatus::Canceled) {
                *counts.entry(issue.area_id).or_insert(0) += 1;
            }
        }
        Ok(counts)
    }

    fn area_overview(&self, args: &Args) -> R<Value> {
        let area = self.resolve_area(&args.required("area")?)?;
        let overview = self.store.area_overview(&area.id)?;
        let decisions = overview
            .recent_decisions
            .iter()
            .map(|c| {
                Ok(obj([
                    ("body", s(&c.body)),
                    ("on", s(self.comment_target(c)?)),
                    ("createdAt", s(&c.created_at)),
                ]))
            })
            .collect::<R<Vec<Value>>>()?;
        Ok(obj([
            ("area", s(&area.key)),
            ("name", s(&area.name)),
            (
                "activeProjects",
                Some(Value::Array(
                    overview
                        .active_projects
                        .iter()
                        .map(|r| {
                            obj([
                                ("id", s(&r.project.id)),
                                ("name", s(&r.project.name)),
                                ("appetite", opt_s(r.project.appetite.clone())),
                                ("progress", s(format!("{}/{}", r.done, r.total))),
                            ])
                        })
                        .collect(),
                )),
            ),
            (
                "activeIssues",
                Some(Value::Array(
                    overview
                        .active_issues
                        .iter()
                        .map(|n| compact(&n.issue))
                        .collect(),
                )),
            ),
            ("recentDecisions", Some(Value::Array(decisions))),
        ]))
    }

    fn create_area(&self, args: &Args) -> R<Value> {
        let area = self.store.create_area(
            &args.required("name")?,
            &args.required("key")?,
            &args.string("color").unwrap_or_default(),
            &args.string("icon").unwrap_or_default(),
            Actor::Claude,
        )?;
        Ok(area_json(&area))
    }

    fn update_area(&self, args: &Args) -> R<Value> {
        let area = self.resolve_area(&args.required("area")?)?;
        let updated = self.store.update_area(
            &area.id,
            args.string("name").as_deref(),
            args.string("key").as_deref(),
            args.string("color").as_deref(),
            args.string("icon").as_deref(),
            Actor::Claude,
        )?;
        Ok(area_json(&updated))
    }

    // MARK: - Projektit

    fn list_projects(&self, args: &Args) -> R<Value> {
        let area = args
            .string("area")
            .map(|a| self.resolve_area(&a))
            .transpose()?;
        let status = args
            .string("status")
            .map(|s| parse_project_status(&s))
            .transpose()?;
        let rows = self
            .store
            .project_rows(area.as_ref().map(|a| a.id.as_str()))?;
        Ok(Value::Array(
            rows.iter()
                .filter(|r| status.is_none_or(|st| r.project.status == st))
                .map(|r| {
                    obj([
                        ("id", s(&r.project.id)),
                        ("name", s(&r.project.name)),
                        ("area", s(&r.area_key)),
                        ("status", s(r.project.status.as_str())),
                        ("appetite", opt_s(r.project.appetite.clone())),
                        ("progress", s(format!("{}/{}", r.done, r.total))),
                    ])
                })
                .collect(),
        ))
    }

    fn get_project(&self, args: &Args) -> R<Value> {
        let scope = args
            .string("area")
            .map(|a| self.resolve_area(&a))
            .transpose()?;
        let project = self.resolve_project(&args.required("project")?, scope.as_ref())?;
        let area = self.store.area(&project.area_id)?;
        let mut issues = self.store.issues(None, Some(&project.id))?;
        issues.sort_by(issue_order);
        let (filled, total) = Brief::readiness(&project.brief);
        // Projektin omat päätökset ja sen issueiden päätökset, uusin ensin, enintään 5.
        let mut decisions: Vec<(Comment, Option<String>)> = self
            .store
            .comments_for_project(&project.id, Some(CommentKind::Decision))?
            .into_iter()
            .map(|c| (c, None))
            .collect();
        for issue in &issues {
            for c in self
                .store
                .comments_for_issue(&issue.id, Some(CommentKind::Decision))?
            {
                decisions.push((c, Some(issue.identifier.clone())));
            }
        }
        decisions.sort_by(|a, b| b.0.created_at.cmp(&a.0.created_at));
        decisions.truncate(5);
        Ok(obj([
            ("id", s(&project.id)),
            ("name", s(&project.name)),
            ("area", s(&area.key)),
            ("status", s(project.status.as_str())),
            ("appetite", opt_s(project.appetite.clone())),
            ("targetDate", opt_s(project.target_date.clone())),
            ("readiness", s(format!("{filled}/{total}"))),
            ("brief", s(&project.brief)),
            (
                "issues",
                Some(Value::Array(issues.iter().map(compact).collect())),
            ),
            (
                "decisions",
                Some(Value::Array(
                    decisions
                        .iter()
                        .map(|(c, on)| {
                            obj([
                                ("body", s(&c.body)),
                                ("author", s(author(c.author))),
                                ("createdAt", s(&c.created_at)),
                                ("on", opt_s(on.clone())),
                            ])
                        })
                        .collect(),
                )),
            ),
        ]))
    }

    fn create_project(&self, args: &Args) -> R<Value> {
        let area = self.resolve_area(&args.required("area")?)?;
        let status = args
            .string("status")
            .map(|s| parse_project_status(&s))
            .transpose()?;
        let target = args
            .string("targetDate")
            .map(|d| validated_day(&d))
            .transpose()?;
        let project = self.store.create_project(
            &area.id,
            &args.required("name")?,
            status.unwrap_or(ProjectStatus::Backlog),
            args.string("appetite").as_deref(),
            target.as_deref(),
            args.string("brief").as_deref(),
            Actor::Claude,
        )?;
        Ok(project_json(&project, &area.key))
    }

    fn update_project(&self, args: &Args) -> R<Value> {
        let scope = args
            .string("area")
            .map(|a| self.resolve_area(&a))
            .transpose()?;
        let project = self.resolve_project(&args.required("project")?, scope.as_ref())?;
        let patch = ProjectPatch {
            name: args.string("name"),
            status: args
                .string("status")
                .map(|s| parse_project_status(&s))
                .transpose()?,
            appetite: args.optional("appetite"),
            target_date: args
                .optional("targetDate")
                .map(|d| d.map(|d| validated_day(&d)).transpose())
                .transpose()?,
            sort_order: None,
        };
        let updated = self
            .store
            .update_project(&project.id, &patch, Actor::Claude)?;
        Ok(project_json(
            &updated,
            &self.store.area(&updated.area_id)?.key,
        ))
    }

    fn save_brief(&self, args: &Args) -> R<Value> {
        let scope = args
            .string("area")
            .map(|a| self.resolve_area(&a))
            .transpose()?;
        let project = self.resolve_project(&args.required("project")?, scope.as_ref())?;
        let markdown = args
            .string("markdown")
            .ok_or_else(|| StoreError::invalid("Parameter markdown is missing"))?;
        self.store
            .save_brief(&project.id, &markdown, Actor::Claude)?;
        let (filled, total) = Brief::readiness(&markdown);
        Ok(obj([
            ("project", s(&project.name)),
            ("readiness", s(format!("{filled}/{total}"))),
        ]))
    }

    // MARK: - Issuet

    fn list_issues(&self, args: &Args) -> R<Value> {
        let area = args
            .string("area")
            .map(|a| self.resolve_area(&a))
            .transpose()?;
        let project = args
            .string("project")
            .map(|p| self.resolve_project(&p, area.as_ref()))
            .transpose()?;
        let status = args
            .string("status")
            .map(|s| parse_issue_status(&s))
            .transpose()?;
        let cycle = args
            .string("cycle")
            .map(|c| self.resolve_cycle(&c))
            .transpose()?;
        let limit = args
            .int("limit")
            .unwrap_or(DEFAULT_LIMIT)
            .clamp(1, MAX_LIMIT) as usize;
        let mut issues: Vec<Issue> = self
            .store
            .issues(
                area.as_ref().map(|a| a.id.as_str()),
                project.as_ref().map(|p| p.id.as_str()),
            )?
            .into_iter()
            .filter(|i| status.is_none_or(|s| i.status == s))
            .filter(|i| {
                cycle
                    .as_ref()
                    .is_none_or(|c| i.cycle_id.as_deref() == Some(c.id.as_str()))
            })
            .collect();
        issues.sort_by(issue_order);
        Ok(Value::Array(
            issues.iter().take(limit).map(compact).collect(),
        ))
    }

    fn get_issue(&self, args: &Args) -> R<Value> {
        let issue = self
            .store
            .issue_by_identifier(&args.required("id")?, false)?;
        let detail = self.store.issue_detail(&issue.id)?;
        let project = issue
            .project_id
            .as_ref()
            .map(|p| self.store.project(p))
            .transpose()?;
        let parent = detail.parent.as_ref().map(|p| p.identifier.clone());
        let label_names: Vec<Value> = detail
            .node
            .labels
            .iter()
            .map(|l| Value::String(l.name.clone()))
            .collect();
        let mut children: Vec<&IssueNode> = detail.children.iter().collect();
        children.sort_by_key(|n| n.issue.number);
        let summary = project
            .as_ref()
            .map(|p| Brief::summary(&p.brief))
            .unwrap_or_default();
        Ok(obj([
            ("id", s(&issue.identifier)),
            ("title", s(&issue.title)),
            ("status", s(issue.status.as_str())),
            ("priority", i(issue.priority.raw())),
            ("description", non_empty(&issue.description)),
            ("project", opt_s(project.map(|p| p.name))),
            ("cycle", opt_s(detail.node.cycle_name.clone())),
            ("parent", opt_s(parent)),
            (
                "labels",
                (!label_names.is_empty()).then_some(Value::Array(label_names)),
            ),
            ("dueDate", opt_s(issue.due_date.clone())),
            (
                "subIssues",
                (!children.is_empty()).then(|| {
                    Value::Array(
                        children
                            .iter()
                            .map(|n| {
                                obj([
                                    ("id", s(&n.issue.identifier)),
                                    ("title", s(&n.issue.title)),
                                    ("status", s(n.issue.status.as_str())),
                                    ("priority", i(n.issue.priority.raw())),
                                ])
                            })
                            .collect(),
                    )
                }),
            ),
            (
                "comments",
                (!detail.comments.is_empty()).then(|| {
                    Value::Array(
                        detail
                            .comments
                            .iter()
                            .map(|c| {
                                obj([
                                    ("author", s(author(c.author))),
                                    ("kind", s(c.kind.as_str())),
                                    ("body", s(&c.body)),
                                    ("createdAt", s(&c.created_at)),
                                ])
                            })
                            .collect(),
                    )
                }),
            ),
            ("brief", non_empty(&summary)),
        ]))
    }

    fn create_issue(&self, args: &Args) -> R<Value> {
        let area = self.resolve_area(&args.required("area")?)?;
        let new = NewIssue {
            area_id: area.id.clone(),
            title: args.required("title")?,
            description: args.string("description").unwrap_or_default(),
            status: args
                .string("status")
                .map(|s| parse_issue_status(&s))
                .transpose()?,
            priority: args
                .value("priority")
                .map(parse_priority)
                .transpose()?
                .unwrap_or_default(),
            project_id: args
                .string("project")
                .map(|p| self.resolve_project(&p, Some(&area)).map(|p| p.id))
                .transpose()?,
            cycle_id: args
                .string("cycle")
                .map(|c| self.resolve_cycle(&c).map(|c| c.id))
                .transpose()?,
            parent_id: args
                .string("parent")
                .map(|p| self.store.issue_by_identifier(&p, false).map(|i| i.id))
                .transpose()?,
            label_ids: args
                .string_array("labels")?
                .map(|l| self.resolve_labels(&l))
                .transpose()?
                .unwrap_or_default(),
            due_date: args
                .string("dueDate")
                .map(|d| validated_day(&d))
                .transpose()?,
        };
        Ok(compact(&self.store.create_issue(&new, Actor::Claude)?))
    }

    fn update_issue(&self, args: &Args) -> R<Value> {
        let issue = self
            .store
            .issue_by_identifier(&args.required("id")?, false)?;
        let area = self.store.area(&issue.area_id)?;
        let patch = IssuePatch {
            title: args.string("title"),
            description: args.string("description"),
            status: args
                .string("status")
                .map(|s| parse_issue_status(&s))
                .transpose()?,
            priority: args.value("priority").map(parse_priority).transpose()?,
            project_id: args
                .optional("project")
                .map(|p| {
                    p.map(|p| self.resolve_project(&p, Some(&area)).map(|p| p.id))
                        .transpose()
                })
                .transpose()?,
            cycle_id: args
                .optional("cycle")
                .map(|c| c.map(|c| self.resolve_cycle(&c).map(|c| c.id)).transpose())
                .transpose()?,
            parent_id: args
                .optional("parent")
                .map(|p| {
                    p.map(|p| self.store.issue_by_identifier(&p, false).map(|i| i.id))
                        .transpose()
                })
                .transpose()?,
            label_ids: args
                .string_array("labels")?
                .map(|l| self.resolve_labels(&l))
                .transpose()?,
            due_date: args
                .optional("dueDate")
                .map(|d| d.map(|d| validated_day(&d)).transpose())
                .transpose()?,
            sort_order: None,
        };
        Ok(compact(&self.store.update_issue(
            &issue.id,
            &patch,
            Actor::Claude,
        )?))
    }

    fn archive_issue(&self, args: &Args) -> R<Value> {
        let issue = self
            .store
            .issue_by_identifier(&args.required("id")?, false)?;
        self.store.archive_issue(&issue.id, Actor::Claude)?;
        Ok(obj([
            ("id", s(&issue.identifier)),
            ("archived", Some(Value::Bool(true))),
        ]))
    }

    // MARK: - Kommentit, labelit, cyclet, haku

    fn add_comment(&self, args: &Args) -> R<Value> {
        let kind = match args.string("kind") {
            Some(raw) => CommentKind::parse(&raw.to_lowercase()).ok_or_else(|| {
                StoreError::invalid(format!(
                    "Unknown comment kind: {raw} (allowed: note, decision, progress)"
                ))
            })?,
            None => CommentKind::Note,
        };
        let body = args.required("body")?;
        let comment = match (args.string("issue"), args.string("project")) {
            (Some(issue_ref), None) => {
                let issue = self.store.issue_by_identifier(&issue_ref, false)?;
                self.store
                    .add_comment(Some(&issue.id), None, &body, kind, Actor::Claude)?
            }
            (None, Some(project_ref)) => {
                let scope = args
                    .string("area")
                    .map(|a| self.resolve_area(&a))
                    .transpose()?;
                let project = self.resolve_project(&project_ref, scope.as_ref())?;
                self.store
                    .add_comment(None, Some(&project.id), &body, kind, Actor::Claude)?
            }
            _ => {
                return Err(StoreError::invalid(
                    "Give either issue or project, not both or neither",
                ))
            }
        };
        Ok(obj([
            ("id", s(&comment.id)),
            ("kind", s(comment.kind.as_str())),
            ("on", s(self.comment_target(&comment)?)),
        ]))
    }

    fn list_labels(&self) -> R<Value> {
        Ok(Value::Array(
            self.store
                .labels()?
                .iter()
                .map(|l| obj([("name", s(&l.name)), ("color", non_empty(&l.color))]))
                .collect(),
        ))
    }

    fn create_label(&self, args: &Args) -> R<Value> {
        let label = self.store.create_label(
            &args.required("name")?,
            &args.string("color").unwrap_or_default(),
            Actor::Claude,
        )?;
        Ok(obj([
            ("name", s(&label.name)),
            ("color", non_empty(&label.color)),
        ]))
    }

    fn list_cycles(&self) -> R<Value> {
        let current = self.store.current_cycle()?.map(|c| c.id);
        Ok(Value::Array(
            self.store
                .cycles()?
                .iter()
                .map(|c| {
                    obj([
                        ("name", s(&c.name)),
                        ("startsOn", s(&c.starts_on)),
                        ("endsOn", s(&c.ends_on)),
                        (
                            "current",
                            (current.as_deref() == Some(c.id.as_str()))
                                .then_some(Value::Bool(true)),
                        ),
                    ])
                })
                .collect(),
        ))
    }

    fn create_cycle(&self, args: &Args) -> R<Value> {
        let cycle = self.store.create_cycle(
            &args.required("name")?,
            &args.required("startsOn")?,
            &args.required("endsOn")?,
            Actor::Claude,
        )?;
        Ok(obj([
            ("name", s(&cycle.name)),
            ("startsOn", s(&cycle.starts_on)),
            ("endsOn", s(&cycle.ends_on)),
        ]))
    }

    fn search(&self, args: &Args) -> R<Value> {
        let limit = args.int("limit").unwrap_or(20).clamp(1, DEFAULT_LIMIT) as usize;
        Ok(Value::Array(
            self.store
                .search(&args.required("query")?, limit)?
                .iter()
                .map(|hit| match hit.kind {
                    SearchKind::Issue => obj([
                        ("kind", s("issue")),
                        ("id", s(&hit.subtitle)),
                        ("title", s(&hit.title)),
                    ]),
                    SearchKind::Project => obj([
                        ("kind", s("project")),
                        ("id", s(&hit.id)),
                        ("title", s(&hit.title)),
                        ("area", s(&hit.subtitle)),
                    ]),
                })
                .collect(),
        ))
    }

    // MARK: - Viittausten ratkaisu

    /// Alue avaimella, nimellä tai id:llä (kirjainkoosta välittämättä).
    fn resolve_area(&self, reference: &str) -> R<Area> {
        let trimmed = reference.trim();
        match self.store.area_by_key(trimmed) {
            Ok(area) => Ok(area),
            Err(error) => self
                .store
                .areas()?
                .into_iter()
                .find(|a| same_text(&a.name, trimmed) || a.id == trimmed)
                .ok_or(error),
        }
    }

    /// Projekti id:llä tai nimellä (valinnaisesti alueen sisällä).
    fn resolve_project(&self, reference: &str, area: Option<&Area>) -> R<Project> {
        let trimmed = reference.trim();
        if let Ok(project) = self.store.project(trimmed) {
            if area.is_none_or(|a| a.id == project.area_id) {
                return Ok(project);
            }
        }
        let matches: Vec<Project> = self
            .store
            .projects(area.map(|a| a.id.as_str()))?
            .into_iter()
            .filter(|p| same_text(&p.name, trimmed))
            .collect();
        match matches.len() {
            0 => {
                let scope = area
                    .map(|a| format!(" in area {}", a.key))
                    .unwrap_or_default();
                Err(StoreError::not_found(format!(
                    "Project {trimmed}{scope} not found"
                )))
            }
            1 => Ok(matches.into_iter().next().expect("yksi osuma")),
            _ => Err(StoreError::invalid(format!(
                "Several projects are named {trimmed}; also give area or the project id"
            ))),
        }
    }

    fn resolve_cycle(&self, reference: &str) -> R<Cycle> {
        let trimmed = reference.trim();
        self.store
            .cycles()?
            .into_iter()
            .find(|c| c.id == trimmed || same_text(&c.name, trimmed))
            .ok_or_else(|| StoreError::not_found(format!("Cycle {trimmed} not found")))
    }

    fn resolve_labels(&self, references: &[String]) -> R<Vec<String>> {
        let labels = self.store.labels()?;
        references
            .iter()
            .map(|r| {
                let trimmed = r.trim();
                labels
                    .iter()
                    .find(|l| l.id == trimmed || same_text(&l.name, trimmed))
                    .map(|l| l.id.clone())
                    .ok_or_else(|| StoreError::not_found(format!("Label {trimmed} not found")))
            })
            .collect()
    }

    fn comment_target(&self, comment: &Comment) -> R<String> {
        if let Some(issue_id) = &comment.issue_id {
            return Ok(self.store.issue(issue_id)?.identifier);
        }
        if let Some(project_id) = &comment.project_id {
            return Ok(self.store.project(project_id)?.name);
        }
        Ok(String::new())
    }

    pub fn definitions(&self) -> Vec<ToolDefinition> {
        definitions()
    }
}

// MARK: - Arvojen jäsennys

fn icon(value: &str) -> String {
    if value.trim().is_empty() {
        DEFAULT_AREA_ICON.into()
    } else {
        value.into()
    }
}

/// Kirjoittaja Claudelle: kannan vakio `sami` näkyy muodossa `user`.
fn author(actor: Actor) -> &'static str {
    match actor {
        Actor::Sami => "user",
        Actor::Claude => "claude",
    }
}

fn area_json(area: &Area) -> Value {
    obj([
        ("key", s(&area.key)),
        ("name", s(&area.name)),
        ("icon", s(icon(&area.icon))),
    ])
}

fn project_json(project: &Project, area_key: &str) -> Value {
    obj([
        ("id", s(&project.id)),
        ("name", s(&project.name)),
        ("area", s(area_key)),
        ("status", s(project.status.as_str())),
        ("appetite", opt_s(project.appetite.clone())),
        ("targetDate", opt_s(project.target_date.clone())),
    ])
}

fn compact(issue: &Issue) -> Value {
    json!({"id": issue.identifier, "title": issue.title, "status": issue.status.as_str(), "priority": issue.priority.raw()})
}

fn normalized(raw: &str) -> String {
    raw.to_lowercase()
        .chars()
        .filter(|c| !" _-".contains(*c))
        .collect()
}

fn parse_issue_status(raw: &str) -> R<IssueStatus> {
    IssueStatus::ALL
        .iter()
        .copied()
        .find(|s| normalized(s.as_str()) == normalized(raw))
        .ok_or_else(|| {
            let allowed: Vec<&str> = IssueStatus::ALL.iter().map(|s| s.as_str()).collect();
            StoreError::invalid(format!(
                "Unknown issue status: {raw} (allowed: {})",
                allowed.join(", ")
            ))
        })
}

fn parse_project_status(raw: &str) -> R<ProjectStatus> {
    ProjectStatus::ALL
        .iter()
        .copied()
        .find(|s| normalized(s.as_str()) == normalized(raw))
        .ok_or_else(|| {
            let allowed: Vec<&str> = ProjectStatus::ALL.iter().map(|s| s.as_str()).collect();
            StoreError::invalid(format!(
                "Unknown project status: {raw} (allowed: {})",
                allowed.join(", ")
            ))
        })
}

fn parse_priority(value: &Value) -> R<Priority> {
    if let Some(p) = int_value(value).and_then(Priority::from_i64) {
        return Ok(p);
    }
    let named = value
        .as_str()
        .and_then(|raw| match raw.to_lowercase().as_str() {
            "none" | "ei" => Some(Priority::None),
            "urgent" => Some(Priority::Urgent),
            "high" => Some(Priority::High),
            "medium" => Some(Priority::Medium),
            "low" => Some(Priority::Low),
            _ => None,
        });
    named.ok_or_else(|| {
        StoreError::invalid(format!(
            "Unknown priority: {} (0 = none, 1 = urgent, 2 = high, 3 = medium, 4 = low)",
            serialize(value)
        ))
    })
}

fn validated_day(raw: &str) -> R<String> {
    let day = raw.trim();
    let shaped = day.len() == 10
        && day.bytes().enumerate().all(|(i, c)| {
            if i == 4 || i == 7 {
                c == b'-'
            } else {
                c.is_ascii_digit()
            }
        });
    if !shaped {
        return Err(StoreError::invalid(format!(
            "Date must be in the form YYYY-MM-DD: {raw}"
        )));
    }
    Ok(day.to_string())
}

/// Tila-järjestys, sitten prioriteetti (ei prioriteettia viimeisenä), sitten uusin muutos.
fn issue_order(a: &Issue, b: &Issue) -> Ordering {
    let pos = |s: IssueStatus| IssueStatus::ALL.iter().position(|x| *x == s).unwrap_or(0);
    let rank = |p: Priority| {
        if p == Priority::None {
            i64::MAX
        } else {
            p.raw()
        }
    };
    pos(a.status)
        .cmp(&pos(b.status))
        .then_with(|| rank(a.priority).cmp(&rank(b.priority)))
        .then_with(|| b.updated_at.cmp(&a.updated_at))
        .then_with(|| a.number.cmp(&b.number))
}

// MARK: - Parametrit

struct Args<'a>(&'a Map<String, Value>);

impl Args<'_> {
    /// Merkkijono (luvut muutetaan tekstiksi); puuttuva tai `null` → `None`.
    fn string(&self, key: &str) -> Option<String> {
        match self.0.get(key) {
            Some(Value::String(s)) => Some(s.clone()),
            Some(Value::Number(n)) if n.is_i64() => Some(n.to_string()),
            _ => None,
        }
    }

    fn required(&self, key: &str) -> R<String> {
        self.string(key)
            .filter(|v| !v.trim().is_empty())
            .ok_or_else(|| StoreError::invalid(format!("Parameter {key} is missing")))
    }

    fn int(&self, key: &str) -> Option<i64> {
        self.0.get(key).and_then(int_value)
    }

    /// Arvo, jos annettu eikä `null`.
    fn value(&self, key: &str) -> Option<&Value> {
        self.0.get(key).filter(|v| !v.is_null())
    }

    /// Päivityskenttä: puuttuu → `None` (ei muutosta), `null` tai tyhjä → `Some(None)` (tyhjennä).
    fn optional(&self, key: &str) -> Option<Option<String>> {
        let value = self.0.get(key)?;
        if value.is_null() {
            return Some(None);
        }
        Some(self.string(key).filter(|t| !t.is_empty()))
    }

    /// Merkkijonolista; yksittäinen merkkijono kelpaa myös.
    fn string_array(&self, key: &str) -> R<Option<Vec<String>>> {
        let invalid = || StoreError::invalid(format!("Parameter {key} must be a list of strings"));
        match self.0.get(key) {
            None | Some(Value::Null) => Ok(None),
            Some(Value::String(s)) => Ok(Some(vec![s.clone()])),
            Some(Value::Array(items)) => items
                .iter()
                .map(|v| v.as_str().map(str::to_string).ok_or_else(invalid))
                .collect::<R<_>>()
                .map(Some),
            _ => Err(invalid()),
        }
    }
}

// MARK: - Työkalumääritykset

fn prop(kind: &str, description: &str) -> Value {
    json!({"type": kind, "description": description})
}

/// Kenttä, joka hyväksyy useamman tyypin. `anyOf`, koska kaikki asiakkaat eivät hyväksy `type`-listaa.
fn any_of(types: &[&str], description: &str) -> Value {
    json!({"anyOf": types.iter().map(|t| json!({"type": t})).collect::<Vec<_>>(), "description": description})
}

fn nullable_text(description: &str) -> Value {
    any_of(&["string", "null"], description)
}

fn tool(
    name: &'static str,
    description: &str,
    properties: Vec<(&str, Value)>,
    required: &[&str],
) -> ToolDefinition {
    let mut schema = json!({"type": "object", "properties": properties.into_iter().map(|(k, v)| (k.to_string(), v)).collect::<Map<_, _>>()});
    if !required.is_empty() {
        schema["required"] = json!(required);
    }
    ToolDefinition {
        name,
        description: description.to_string(),
        input_schema: schema,
    }
}

fn definitions() -> Vec<ToolDefinition> {
    const TEXT: &str = "string";
    let area_ref = || prop(TEXT, "Area key (e.g. SISU) or name");
    let project_ref = || prop(TEXT, "Project id or name");
    let area_scope = || prop(TEXT, "Area to look the project up in by name (key or name)");
    let issue_ref = || prop(TEXT, "Issue identifier, e.g. SISU-12");
    let issue_status = || {
        prop(
            TEXT,
            "Issue status: backlog, todo, inProgress, inReview, done, canceled",
        )
    };
    let project_status = || {
        prop(
            TEXT,
            "Project status: backlog, shaping, shaped, inProgress, done, canceled",
        )
    };
    let priority = || {
        any_of(
            &["integer", "string"],
            "Priority: 0 = none, 1 = urgent, 2 = high, 3 = medium, 4 = low",
        )
    };
    let day = || prop(TEXT, "Date as YYYY-MM-DD");
    let labels =
        || json!({"type": "array", "items": {"type": "string"}, "description": "Label names"});

    vec![
        tool("list_areas", "Lists areas: key, name, open issues and projects in progress.", vec![], &[]),
        tool(
            "get_area_overview",
            "Area overview: projects in progress, active issues and the latest decisions.",
            vec![("area", area_ref())],
            &["area"],
        ),
        tool(
            "create_area",
            "Creates an area. The key is 2–5 characters (A–Z, 0–9) and prefixes issue identifiers.",
            vec![
                ("name", prop(TEXT, "Area name")),
                ("key", prop(TEXT, "Area key, e.g. SISU")),
                ("icon", prop(TEXT, "Icon: an SF Symbol name, not an emoji (e.g. brain.head.profile, map, pawprint)")),
                ("color", prop(TEXT, "Color, e.g. #5E6AD2")),
            ],
            &["name", "key"],
        ),
        tool(
            "update_area",
            "Updates an area's name, key, icon or color. Only the given fields change.",
            vec![
                ("area", area_ref()),
                ("name", prop(TEXT, "New name")),
                ("key", prop(TEXT, "New key")),
                ("icon", prop(TEXT, "New icon: an SF Symbol name, not an emoji")),
                ("color", prop(TEXT, "New color")),
            ],
            &["area"],
        ),
        tool(
            "list_projects",
            "Lists projects compactly (id, name, area, status, appetite, progress).",
            vec![("area", area_ref()), ("status", project_status())],
            &[],
        ),
        tool(
            "get_project",
            "The project's full brief, a compact list of its issues and the latest 5 decisions.",
            vec![("project", project_ref()), ("area", area_scope())],
            &["project"],
        ),
        tool(
            "create_project",
            "Creates a project in an area. Without a brief the project gets the standard sections (Problem, Appetite, Scope, Out of scope, Done when, Dependencies, Open questions).",
            vec![
                ("area", area_ref()),
                ("name", prop(TEXT, "Project name")),
                ("status", project_status()),
                ("appetite", prop(TEXT, "Appetite, e.g. 2 weeks")),
                ("targetDate", day()),
                ("brief", prop(TEXT, "Brief as markdown (## Section headings)")),
            ],
            &["area", "name"],
        ),
        tool(
            "update_project",
            "Updates a project's name, status, appetite or target date. null clears a field.",
            vec![
                ("project", project_ref()),
                ("area", area_scope()),
                ("name", prop(TEXT, "New name")),
                ("status", project_status()),
                ("appetite", nullable_text("Appetite or null")),
                ("targetDate", nullable_text("YYYY-MM-DD or null")),
            ],
            &["project"],
        ),
        tool(
            "save_brief",
            "Replaces the project's brief with markdown. Use ## Section headings.",
            vec![
                ("project", project_ref()),
                ("area", area_scope()),
                ("markdown", prop(TEXT, "The whole brief as markdown")),
            ],
            &["project", "markdown"],
        ),
        tool(
            "list_issues",
            "Lists issues compactly (identifier, title, status, priority). Archived issues are not shown.",
            vec![
                ("area", area_ref()),
                ("project", project_ref()),
                ("status", issue_status()),
                ("cycle", prop(TEXT, "Cycle name")),
                ("limit", prop("integer", "At most this many (default 50)")),
            ],
            &[],
        ),
        tool(
            "get_issue",
            "Everything about an issue in one call: description, sub-issues, comments and a summary of the project's brief.",
            vec![("id", issue_ref())],
            &["id"],
        ),
        tool(
            "create_issue",
            "Creates an issue in an area. Project, cycle and labels are given by name, the parent by identifier.",
            vec![
                ("area", area_ref()),
                ("title", prop(TEXT, "Title")),
                ("description", prop(TEXT, "Description as markdown")),
                ("status", issue_status()),
                ("priority", priority()),
                ("project", project_ref()),
                ("cycle", prop(TEXT, "Cycle name")),
                ("parent", prop(TEXT, "Parent issue identifier")),
                ("labels", labels()),
                ("dueDate", day()),
            ],
            &["area", "title"],
        ),
        tool(
            "update_issue",
            "Updates an issue. Only the given fields change; null clears the project, cycle, parent or due date, and labels replaces the whole label list.",
            vec![
                ("id", issue_ref()),
                ("title", prop(TEXT, "New title")),
                ("description", prop(TEXT, "New description")),
                ("status", issue_status()),
                ("priority", priority()),
                ("project", nullable_text("Project name/id or null")),
                ("cycle", nullable_text("Cycle name or null")),
                ("parent", nullable_text("Parent issue or null")),
                ("labels", labels()),
                ("dueDate", nullable_text("YYYY-MM-DD or null")),
            ],
            &["id"],
        ),
        tool(
            "archive_issue",
            "Archives an issue (deletion; can be restored in the app).",
            vec![("id", issue_ref())],
            &["id"],
        ),
        tool(
            "add_comment",
            "Adds a comment to an issue or a project. Kind: note (default), decision or progress.",
            vec![
                ("issue", issue_ref()),
                ("project", project_ref()),
                ("area", area_scope()),
                ("body", prop(TEXT, "Comment as markdown")),
                ("kind", prop(TEXT, "note, decision or progress")),
            ],
            &["body"],
        ),
        tool("list_labels", "Lists labels.", vec![], &[]),
        tool(
            "create_label",
            "Creates a label.",
            vec![("name", prop(TEXT, "Name")), ("color", prop(TEXT, "Color"))],
            &["name"],
        ),
        tool("list_cycles", "Lists cycles (e.g. Build A, Build B, Cooldown) and marks the current one.", vec![], &[]),
        tool(
            "create_cycle",
            "Creates a cycle. Dates are inclusive.",
            vec![("name", prop(TEXT, "Name, e.g. Build A")), ("startsOn", day()), ("endsOn", day())],
            &["name", "startsOn", "endsOn"],
        ),
        tool(
            "search",
            "Searches text in issue titles and descriptions and in project names and briefs.",
            vec![("query", prop(TEXT, "Search text")), ("limit", prop("integer", "At most this many (default 20)"))],
            &["query"],
        ),
    ]
}
