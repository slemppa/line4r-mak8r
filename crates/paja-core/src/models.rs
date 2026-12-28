use rusqlite::Row;
use serde::{Deserialize, Deserializer, Serialize};
use serde_repr::{Deserialize_repr, Serialize_repr};

/// Virhe, jonka viesti näytetään käyttäjälle sellaisenaan.
#[derive(Debug, thiserror::Error)]
pub enum StoreError {
    /// Koko käyttäjälle näytettävä viesti, esim. "Issue SISU-999 not found".
    #[error("{0}")]
    NotFound(String),
    /// Virheellinen syöte; koko viesti.
    #[error("{0}")]
    Invalid(String),
    #[error("SQLite error: {0}")]
    Sql(#[from] rusqlite::Error),
    #[error("{0}")]
    Io(String),
}

impl StoreError {
    pub fn invalid(message: impl Into<String>) -> Self {
        StoreError::Invalid(message.into())
    }
    pub fn not_found(message: impl Into<String>) -> Self {
        StoreError::NotFound(message.into())
    }
}

impl Serialize for StoreError {
    fn serialize<S: serde::Serializer>(&self, s: S) -> std::result::Result<S::Ok, S::Error> {
        s.serialize_str(&self.to_string())
    }
}

pub type Result<T> = std::result::Result<T, StoreError>;

/// Merkkijonoina tallennettavat luetteloarvot: `as_str`, `parse`, `ALL` ja näyttönimi.
macro_rules! string_enum {
    ($(#[$meta:meta])* $name:ident { $($(#[$vmeta:meta])* $variant:ident = $raw:literal => $title:literal),+ $(,)? }) => {
        $(#[$meta])*
        #[derive(Clone, Copy, Debug, PartialEq, Eq, Hash, Serialize, Deserialize)]
        pub enum $name {
            $($(#[$vmeta])* #[serde(rename = $raw)] $variant),+
        }

        impl $name {
            pub const ALL: &'static [$name] = &[$($name::$variant),+];

            pub fn as_str(self) -> &'static str {
                match self { $($name::$variant => $raw),+ }
            }

            pub fn parse(raw: &str) -> Option<Self> {
                match raw { $($raw => Some($name::$variant),)+ _ => None }
            }

            pub fn title(self) -> &'static str {
                match self { $($name::$variant => $title),+ }
            }
        }
    };
}

string_enum!(
    /// Kuka muutoksen teki: Pajan ainoa käyttäjä tai Claude. `sami` on kannan ja rajapinnan
    /// vakioarvo (CHECK-ehdot, versio 3.0.0), ei näytettävä nimi.
    Actor { Sami = "sami" => "You", Claude = "claude" => "Claude" }
);

string_enum!(ProjectStatus {
    Backlog = "backlog" => "Backlog",
    Shaping = "shaping" => "Shaping",
    Shaped = "shaped" => "Shaped",
    InProgress = "inProgress" => "In Progress",
    Done = "done" => "Done",
    Canceled = "canceled" => "Canceled",
});

string_enum!(IssueStatus {
    Backlog = "backlog" => "Backlog",
    Todo = "todo" => "Todo",
    InProgress = "inProgress" => "In Progress",
    InReview = "inReview" => "In Review",
    Done = "done" => "Done",
    Canceled = "canceled" => "Canceled",
});

string_enum!(CommentKind {
    /// Tavallinen kommentti.
    Note = "note" => "Comment",
    /// Tehty päätös.
    Decision = "decision" => "Decision",
    /// Session yhteenveto: mitä tehtiin.
    Progress = "progress" => "Progress",
});

/// 0 = ei prioriteettia, 1 = urgent … 4 = low.
#[derive(Clone, Copy, Debug, PartialEq, Eq, Hash, Serialize_repr, Deserialize_repr, Default)]
#[repr(u8)]
pub enum Priority {
    #[default]
    None = 0,
    Urgent = 1,
    High = 2,
    Medium = 3,
    Low = 4,
}

impl Priority {
    pub const ALL: &'static [Priority] = &[
        Priority::None,
        Priority::Urgent,
        Priority::High,
        Priority::Medium,
        Priority::Low,
    ];

    pub fn from_i64(value: i64) -> Option<Self> {
        match value {
            0 => Some(Priority::None),
            1 => Some(Priority::Urgent),
            2 => Some(Priority::High),
            3 => Some(Priority::Medium),
            4 => Some(Priority::Low),
            _ => None,
        }
    }

    pub fn raw(self) -> i64 {
        self as i64
    }

    pub fn title(self) -> &'static str {
        match self {
            Priority::None => "No priority",
            Priority::Urgent => "Urgent",
            Priority::High => "High",
            Priority::Medium => "Medium",
            Priority::Low => "Low",
        }
    }

    /// Järjestysavain: urgent ensin, ei prioriteettia viimeisenä.
    pub(crate) fn rank(self) -> i64 {
        if self == Priority::None {
            i64::MAX
        } else {
            self.raw()
        }
    }
}

#[derive(Clone, Debug, PartialEq, Eq, Hash, Serialize)]
#[serde(rename_all = "camelCase")]
pub struct Area {
    pub id: String,
    pub key: String,
    pub name: String,
    pub color: String,
    pub icon: String,
    pub sort_order: i64,
    pub issue_counter: i64,
    pub created_at: String,
    pub updated_at: String,
    pub archived_at: Option<String>,
}

#[derive(Clone, Debug, PartialEq, Eq, Hash, Serialize)]
#[serde(rename_all = "camelCase")]
pub struct Project {
    pub id: String,
    pub area_id: String,
    pub name: String,
    pub status: ProjectStatus,
    pub appetite: Option<String>,
    pub target_date: Option<String>,
    pub brief: String,
    pub sort_order: i64,
    pub created_at: String,
    pub updated_at: String,
    pub archived_at: Option<String>,
}

impl Project {
    /// Briefin vakio-osiot tässä järjestyksessä.
    pub const BRIEF_SECTIONS: &'static [&'static str] = &[
        "Problem",
        "Appetite",
        "Scope",
        "Out of scope",
        "Done when",
        "Dependencies",
        "Open questions",
    ];

    /// Vanhojen briefien suomenkieliset otsikot → vakio-osio. Jäsennys hyväksyy molemmat.
    pub const LEGACY_BRIEF_SECTIONS: &'static [(&'static str, &'static str)] = &[
        ("Ongelma", "Problem"),
        ("Ei scopessa", "Out of scope"),
        ("Valmis kun", "Done when"),
        ("Riippuvuudet", "Dependencies"),
        ("Avoimet kysymykset", "Open questions"),
    ];

    /// Uuden projektin brief: seitsemän tyhjää `## Osio` -otsikkoa.
    pub fn brief_template() -> String {
        Self::BRIEF_SECTIONS
            .iter()
            .map(|s| format!("## {s}\n"))
            .collect::<Vec<_>>()
            .join("\n")
    }
}

#[derive(Clone, Debug, PartialEq, Eq, Hash, Serialize)]
#[serde(rename_all = "camelCase")]
pub struct Issue {
    pub id: String,
    pub area_id: String,
    pub area_key: String,
    pub number: i64,
    /// Esim. "SISU-12".
    pub identifier: String,
    pub title: String,
    pub description: String,
    pub status: IssueStatus,
    pub priority: Priority,
    pub project_id: Option<String>,
    pub cycle_id: Option<String>,
    pub parent_id: Option<String>,
    pub label_ids: Vec<String>,
    pub due_date: Option<String>,
    pub sort_order: i64,
    pub created_at: String,
    pub updated_at: String,
    pub completed_at: Option<String>,
    pub archived_at: Option<String>,
}

impl Issue {
    pub(crate) fn refresh_identifier(&mut self) {
        self.identifier = format!("{}-{}", self.area_key, self.number);
    }
}

/// Erottaa puuttuvan kentän (`None` = ei muutosta) `null`-arvosta (`Some(None)` = tyhjennä).
pub(crate) fn double_option<'de, D, T>(d: D) -> std::result::Result<Option<Option<T>>, D::Error>
where
    D: Deserializer<'de>,
    T: Deserialize<'de>,
{
    Option::<T>::deserialize(d).map(Some)
}

/// Uusi issue.
#[derive(Clone, Debug, Default, Deserialize)]
#[serde(rename_all = "camelCase", default)]
pub struct NewIssue {
    pub area_id: String,
    pub title: String,
    pub description: String,
    pub status: Option<IssueStatus>,
    pub priority: Priority,
    pub project_id: Option<String>,
    pub cycle_id: Option<String>,
    pub parent_id: Option<String>,
    pub label_ids: Vec<String>,
    pub due_date: Option<String>,
}

/// Issuen osittainen päivitys. `None` = ei muutosta; valinnaisille kentille `Some(None)` tyhjentää.
#[derive(Clone, Debug, Default, Deserialize)]
#[serde(rename_all = "camelCase", default)]
pub struct IssuePatch {
    pub title: Option<String>,
    pub description: Option<String>,
    pub status: Option<IssueStatus>,
    pub priority: Option<Priority>,
    #[serde(deserialize_with = "double_option")]
    pub project_id: Option<Option<String>>,
    #[serde(deserialize_with = "double_option")]
    pub cycle_id: Option<Option<String>>,
    #[serde(deserialize_with = "double_option")]
    pub parent_id: Option<Option<String>>,
    pub label_ids: Option<Vec<String>>,
    #[serde(deserialize_with = "double_option")]
    pub due_date: Option<Option<String>>,
    pub sort_order: Option<i64>,
}

/// Projektin osittainen päivitys. `None` = ei muutosta; `Some(None)` tyhjentää.
#[derive(Clone, Debug, Default, Deserialize)]
#[serde(rename_all = "camelCase", default)]
pub struct ProjectPatch {
    pub name: Option<String>,
    pub status: Option<ProjectStatus>,
    #[serde(deserialize_with = "double_option")]
    pub appetite: Option<Option<String>>,
    #[serde(deserialize_with = "double_option")]
    pub target_date: Option<Option<String>>,
    pub sort_order: Option<i64>,
}

#[derive(Clone, Debug, PartialEq, Eq, Hash, Serialize)]
#[serde(rename_all = "camelCase")]
pub struct Comment {
    pub id: String,
    pub issue_id: Option<String>,
    pub project_id: Option<String>,
    pub body: String,
    pub kind: CommentKind,
    pub author: Actor,
    pub created_at: String,
    pub updated_at: String,
    pub archived_at: Option<String>,
}

#[derive(Clone, Debug, PartialEq, Eq, Hash, Serialize)]
#[serde(rename_all = "camelCase")]
pub struct Label {
    pub id: String,
    pub name: String,
    pub color: String,
    pub created_at: String,
}

#[derive(Clone, Debug, PartialEq, Eq, Hash, Serialize)]
#[serde(rename_all = "camelCase")]
pub struct Cycle {
    pub id: String,
    pub name: String,
    /// `YYYY-MM-DD`, mukaan lukien.
    pub starts_on: String,
    /// `YYYY-MM-DD`, mukaan lukien.
    pub ends_on: String,
    pub created_at: String,
}

#[derive(Clone, Debug, PartialEq, Eq, Hash, Serialize)]
#[serde(rename_all = "camelCase")]
pub struct Doc {
    pub id: String,
    pub area_id: Option<String>,
    pub project_id: Option<String>,
    pub title: String,
    pub body: String,
    pub created_at: String,
    pub updated_at: String,
    pub archived_at: Option<String>,
}

// MARK: - Rivimuunnokset

fn text(row: &Row, column: &str) -> rusqlite::Result<String> {
    Ok(row.get::<_, Option<String>>(column)?.unwrap_or_default())
}

fn int(row: &Row, column: &str) -> rusqlite::Result<i64> {
    Ok(row.get::<_, Option<i64>>(column)?.unwrap_or_default())
}

fn opt(row: &Row, column: &str) -> rusqlite::Result<Option<String>> {
    row.get(column)
}

impl Area {
    pub(crate) fn from_row(row: &Row) -> rusqlite::Result<Self> {
        Ok(Area {
            id: text(row, "id")?,
            key: text(row, "key")?,
            name: text(row, "name")?,
            color: text(row, "color")?,
            icon: text(row, "icon")?,
            sort_order: int(row, "sortOrder")?,
            issue_counter: int(row, "issueCounter")?,
            created_at: text(row, "createdAt")?,
            updated_at: text(row, "updatedAt")?,
            archived_at: opt(row, "archivedAt")?,
        })
    }
}

impl Project {
    pub(crate) fn from_row(row: &Row) -> rusqlite::Result<Self> {
        Ok(Project {
            id: text(row, "id")?,
            area_id: text(row, "areaId")?,
            name: text(row, "name")?,
            status: ProjectStatus::parse(&text(row, "status")?).unwrap_or(ProjectStatus::Backlog),
            appetite: opt(row, "appetite")?,
            target_date: opt(row, "targetDate")?,
            brief: text(row, "brief")?,
            sort_order: int(row, "sortOrder")?,
            created_at: text(row, "createdAt")?,
            updated_at: text(row, "updatedAt")?,
            archived_at: opt(row, "archivedAt")?,
        })
    }
}

impl Issue {
    /// Odottaa sarakkeet `issues::ISSUE_SELECT`-kyselystä.
    pub(crate) fn from_row(row: &Row) -> rusqlite::Result<Self> {
        let mut label_ids: Vec<String> = text(row, "labelIds")?
            .split(',')
            .filter(|s| !s.is_empty())
            .map(str::to_string)
            .collect();
        label_ids.sort();
        let mut issue = Issue {
            id: text(row, "id")?,
            area_id: text(row, "areaId")?,
            area_key: text(row, "areaKey")?,
            number: int(row, "number")?,
            identifier: String::new(),
            title: text(row, "title")?,
            description: text(row, "description")?,
            status: IssueStatus::parse(&text(row, "status")?).unwrap_or(IssueStatus::Backlog),
            priority: Priority::from_i64(int(row, "priority")?).unwrap_or_default(),
            project_id: opt(row, "projectId")?,
            cycle_id: opt(row, "cycleId")?,
            parent_id: opt(row, "parentId")?,
            label_ids,
            due_date: opt(row, "dueDate")?,
            sort_order: int(row, "sortOrder")?,
            created_at: text(row, "createdAt")?,
            updated_at: text(row, "updatedAt")?,
            completed_at: opt(row, "completedAt")?,
            archived_at: opt(row, "archivedAt")?,
        };
        issue.refresh_identifier();
        Ok(issue)
    }
}

impl Comment {
    pub(crate) fn from_row(row: &Row) -> rusqlite::Result<Self> {
        Ok(Comment {
            id: text(row, "id")?,
            issue_id: opt(row, "issueId")?,
            project_id: opt(row, "projectId")?,
            body: text(row, "body")?,
            kind: CommentKind::parse(&text(row, "kind")?).unwrap_or(CommentKind::Note),
            author: Actor::parse(&text(row, "author")?).unwrap_or(Actor::Sami),
            created_at: text(row, "createdAt")?,
            updated_at: text(row, "updatedAt")?,
            archived_at: opt(row, "archivedAt")?,
        })
    }
}

impl Label {
    pub(crate) fn from_row(row: &Row) -> rusqlite::Result<Self> {
        Ok(Label {
            id: text(row, "id")?,
            name: text(row, "name")?,
            color: text(row, "color")?,
            created_at: text(row, "createdAt")?,
        })
    }
}

impl Cycle {
    pub(crate) fn from_row(row: &Row) -> rusqlite::Result<Self> {
        Ok(Cycle {
            id: text(row, "id")?,
            name: text(row, "name")?,
            starts_on: text(row, "startsOn")?,
            ends_on: text(row, "endsOn")?,
            created_at: text(row, "createdAt")?,
        })
    }
}

impl Doc {
    pub(crate) fn from_row(row: &Row) -> rusqlite::Result<Self> {
        Ok(Doc {
            id: text(row, "id")?,
            area_id: opt(row, "areaId")?,
            project_id: opt(row, "projectId")?,
            title: text(row, "title")?,
            body: text(row, "body")?,
            created_at: text(row, "createdAt")?,
            updated_at: text(row, "updatedAt")?,
            archived_at: opt(row, "archivedAt")?,
        })
    }
}
