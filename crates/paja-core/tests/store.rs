use std::path::PathBuf;
use std::sync::atomic::{AtomicUsize, Ordering};
use std::sync::Arc;
use std::time::Duration;

use paja_core::*;

fn temp_store() -> (tempfile::TempDir, Store) {
    let dir = tempfile::tempdir().unwrap();
    let store = Store::open(dir.path().join("paja.sqlite")).unwrap();
    (dir, store)
}

fn sisu(store: &Store) -> Area {
    store
        .create_area(
            "Sisu the Hedgehog",
            "sisu",
            "#f59e0b",
            "pawprint",
            Actor::Sami,
        )
        .unwrap()
}

fn new_issue(area: &Area, title: &str) -> NewIssue {
    NewIssue {
        area_id: area.id.clone(),
        title: title.into(),
        ..Default::default()
    }
}

fn fixture() -> PathBuf {
    PathBuf::from(env!("CARGO_MANIFEST_DIR")).join("tests/fixtures/legacy.json")
}

// MARK: - Alueet

#[test]
fn area_keys_are_validated_and_unique() {
    let (_d, store) = temp_store();
    let area = sisu(&store);
    assert_eq!(area.key, "SISU");
    assert!(matches!(
        store.create_area("X", "SISU", "", "", Actor::Sami),
        Err(StoreError::Invalid(_))
    ));
    for bad in ["S", "TOOLONG", "1AB", "Ä1"] {
        assert!(
            store.create_area("X", bad, "", "", Actor::Sami).is_err(),
            "{bad}"
        );
    }
    assert!(store.create_area("  ", "AB", "", "", Actor::Sami).is_err());
    assert_eq!(store.area_by_key("sisu").unwrap().id, area.id);
}

#[test]
fn update_area_logs_changes_only_when_something_changes() {
    let (_d, store) = temp_store();
    let area = sisu(&store);
    let same = store
        .update_area(
            &area.id,
            Some("Sisu the Hedgehog"),
            None,
            None,
            None,
            Actor::Claude,
        )
        .unwrap();
    assert_eq!(same.updated_at, area.updated_at);
    let updated = store
        .update_area(
            &area.id,
            None,
            Some("sh"),
            None,
            Some("leaf"),
            Actor::Claude,
        )
        .unwrap();
    assert_eq!(updated.key, "SH");
    assert_eq!(updated.icon, "leaf");
    let inbox = store.inbox(chrono::DateTime::UNIX_EPOCH).unwrap();
    assert_eq!(inbox.len(), 1);
    assert_eq!(inbox[0].summary, "key: SISU → SH, icon: leaf");
}

// MARK: - Issuet

#[test]
fn issue_numbers_come_from_area_counter() {
    let (_d, store) = temp_store();
    let area = sisu(&store);
    let a = store
        .create_issue(&new_issue(&area, "Eka"), Actor::Sami)
        .unwrap();
    let b = store
        .create_issue(&new_issue(&area, "Toka"), Actor::Sami)
        .unwrap();
    assert_eq!((a.number, b.number), (1, 2));
    assert_eq!(b.identifier, "SISU-2");
    assert_eq!(
        store.issue_by_identifier(" sisu-2 ", false).unwrap().id,
        b.id
    );
    assert!(matches!(
        store.issue_by_identifier("SISU-99", false),
        Err(StoreError::NotFound(_))
    ));
    assert!(store.issue_by_identifier("nonsense", false).is_err());
}

#[test]
fn status_change_sets_completed_at() {
    let (_d, store) = temp_store();
    let area = sisu(&store);
    let issue = store
        .create_issue(&new_issue(&area, "Tila"), Actor::Sami)
        .unwrap();
    assert_eq!(issue.status, IssueStatus::Backlog);
    let patch = IssuePatch {
        status: Some(IssueStatus::Done),
        ..Default::default()
    };
    let done = store.update_issue(&issue.id, &patch, Actor::Sami).unwrap();
    assert!(done.completed_at.is_some());
    let patch = IssuePatch {
        status: Some(IssueStatus::Todo),
        ..Default::default()
    };
    assert!(store
        .update_issue(&issue.id, &patch, Actor::Sami)
        .unwrap()
        .completed_at
        .is_none());
}

#[test]
fn double_option_patch_clears_fields() {
    let (_d, store) = temp_store();
    let area = sisu(&store);
    let mut new = new_issue(&area, "Eräpäivä");
    new.due_date = Some("2026-12-01".into());
    let issue = store.create_issue(&new, Actor::Sami).unwrap();
    let keep: IssuePatch = serde_json::from_str(r#"{"title": "Uusi"}"#).unwrap();
    assert_eq!(
        store
            .update_issue(&issue.id, &keep, Actor::Sami)
            .unwrap()
            .due_date
            .as_deref(),
        Some("2026-12-01")
    );
    let clear: IssuePatch = serde_json::from_str(r#"{"dueDate": null}"#).unwrap();
    assert_eq!(
        store
            .update_issue(&issue.id, &clear, Actor::Sami)
            .unwrap()
            .due_date,
        None
    );
}

#[test]
fn relations_are_validated() {
    let (_d, store) = temp_store();
    let area = sisu(&store);
    let other = store
        .create_area("Arkimatka", "ARK", "", "", Actor::Sami)
        .unwrap();
    let foreign = store
        .create_project(
            &other.id,
            "Muu",
            ProjectStatus::Backlog,
            None,
            None,
            None,
            Actor::Sami,
        )
        .unwrap();
    let mut new = new_issue(&area, "Väärä projekti");
    new.project_id = Some(foreign.id.clone());
    assert!(matches!(
        store.create_issue(&new, Actor::Sami),
        Err(StoreError::Invalid(_))
    ));

    let parent = store
        .create_issue(&new_issue(&area, "Ylä"), Actor::Sami)
        .unwrap();
    let mut child_new = new_issue(&area, "Ala");
    child_new.parent_id = Some(parent.id.clone());
    let child = store.create_issue(&child_new, Actor::Sami).unwrap();
    // Kehä: ylä ei voi saada alaa yläissuekseen.
    let patch = IssuePatch {
        parent_id: Some(Some(child.id.clone())),
        ..Default::default()
    };
    assert!(store.update_issue(&parent.id, &patch, Actor::Sami).is_err());
    let own = IssuePatch {
        parent_id: Some(Some(parent.id.clone())),
        ..Default::default()
    };
    assert!(store.update_issue(&parent.id, &own, Actor::Sami).is_err());

    let mut bad_label = new_issue(&area, "Label");
    bad_label.label_ids = vec!["missing".into()];
    assert!(matches!(
        store.create_issue(&bad_label, Actor::Sami),
        Err(StoreError::NotFound(_))
    ));
}

#[test]
fn archived_project_does_not_block_other_edits() {
    let (_d, store) = temp_store();
    let area = sisu(&store);
    let project = store
        .create_project(
            &area.id,
            "Vanha",
            ProjectStatus::Backlog,
            None,
            None,
            None,
            Actor::Sami,
        )
        .unwrap();
    let mut new = new_issue(&area, "Kiinni");
    new.project_id = Some(project.id.clone());
    let issue = store.create_issue(&new, Actor::Sami).unwrap();
    store.archive_project(&project.id, Actor::Sami).unwrap();
    let patch = IssuePatch {
        title: Some("Muutettu".into()),
        ..Default::default()
    };
    assert_eq!(
        store
            .update_issue(&issue.id, &patch, Actor::Sami)
            .unwrap()
            .title,
        "Muutettu"
    );
}

#[test]
fn labels_are_replaced_and_sorted() {
    let (_d, store) = temp_store();
    let area = sisu(&store);
    let bug = store.create_label("Bug", "#f00", Actor::Sami).unwrap();
    let idea = store.create_label("Idea", "", Actor::Sami).unwrap();
    assert!(store.create_label("bug", "", Actor::Sami).is_err());
    let mut new = new_issue(&area, "Labelit");
    new.label_ids = vec![idea.id.clone(), bug.id.clone(), bug.id.clone()];
    let issue = store.create_issue(&new, Actor::Sami).unwrap();
    let mut expected = vec![bug.id.clone(), idea.id.clone()];
    expected.sort();
    assert_eq!(issue.label_ids, expected);
    let groups = store.area_issues(&area.id, IssueTab::All).unwrap();
    let names: Vec<_> = groups[0].issues[0]
        .labels
        .iter()
        .map(|l| l.name.clone())
        .collect();
    assert_eq!(names, ["Bug", "Idea"]);
}

#[test]
fn archive_and_restore() {
    let (_d, store) = temp_store();
    let area = sisu(&store);
    let issue = store
        .create_issue(&new_issue(&area, "Pois"), Actor::Sami)
        .unwrap();
    store.archive_issue(&issue.id, Actor::Claude).unwrap();
    assert!(store.issue_by_identifier("SISU-1", false).is_err());
    assert!(store.issue_by_identifier("SISU-1", true).is_ok());
    assert!(store.issues(None, None).unwrap().is_empty());
    assert!(store
        .add_comment(Some(&issue.id), None, "x", CommentKind::Note, Actor::Sami)
        .is_err());
    store.restore_issue(&issue.id, Actor::Sami).unwrap();
    assert_eq!(store.issues(None, None).unwrap().len(), 1);
}

// MARK: - Listat ja puut

#[test]
fn groups_are_ordered_and_children_nested() {
    let (_d, store) = temp_store();
    let area = sisu(&store);
    let mut low = new_issue(&area, "Matala");
    low.status = Some(IssueStatus::Todo);
    low.priority = Priority::Low;
    let low = store.create_issue(&low, Actor::Sami).unwrap();
    let mut urgent = new_issue(&area, "Kiire");
    urgent.status = Some(IssueStatus::Todo);
    urgent.priority = Priority::Urgent;
    store.create_issue(&urgent, Actor::Sami).unwrap();
    let mut none = new_issue(&area, "Ei prio");
    none.status = Some(IssueStatus::Todo);
    store.create_issue(&none, Actor::Sami).unwrap();
    let mut child = new_issue(&area, "Lapsi");
    child.status = Some(IssueStatus::InProgress);
    child.parent_id = Some(low.id.clone());
    store.create_issue(&child, Actor::Sami).unwrap();

    let groups = store.my_issues(IssueTab::Active).unwrap();
    assert_eq!(
        groups.len(),
        1,
        "lapsi on yläissuen alla, ei omassa ryhmässään"
    );
    let titles: Vec<_> = groups[0]
        .issues
        .iter()
        .map(|n| n.issue.title.as_str())
        .collect();
    assert_eq!(titles, ["Kiire", "Matala", "Ei prio"]);
    assert_eq!(groups[0].issues[1].children[0].issue.title, "Lapsi");
    assert_eq!(store.issue_count(None, IssueTab::Active).unwrap(), 4);
    assert_eq!(
        store
            .issue_count(Some(&area.id), IssueTab::Backlog)
            .unwrap(),
        0
    );
}

#[test]
fn project_rows_and_detail() {
    let (_d, store) = temp_store();
    let area = sisu(&store);
    let project = store
        .create_project(
            &area.id,
            "Peli",
            ProjectStatus::Shaping,
            Some("2 weeks"),
            None,
            None,
            Actor::Sami,
        )
        .unwrap();
    assert_eq!(project.brief, Project::brief_template());
    for (title, status) in [
        ("A", IssueStatus::Done),
        ("B", IssueStatus::Todo),
        ("C", IssueStatus::Canceled),
    ] {
        let mut new = new_issue(&area, title);
        new.project_id = Some(project.id.clone());
        new.status = Some(status);
        store.create_issue(&new, Actor::Sami).unwrap();
    }
    let rows = store.project_rows(Some(&area.id)).unwrap();
    assert_eq!((rows[0].done, rows[0].total), (1, 2));
    store
        .add_comment(
            None,
            Some(&project.id),
            "Päätetty",
            CommentKind::Decision,
            Actor::Claude,
        )
        .unwrap();
    store
        .save_doc(None, None, Some(&project.id), "Muistiot", "x", Actor::Sami)
        .unwrap();
    let detail = store.project_detail(&project.id).unwrap();
    assert_eq!(detail.decisions.len(), 1);
    assert_eq!(detail.docs.len(), 1);
    assert_eq!(detail.docs[0].area_id.as_deref(), Some(area.id.as_str()));
    assert_eq!(detail.issue_groups.len(), 3);
    store
        .save_brief(&project.id, "## Problem\nX\n## Done when\nY", Actor::Sami)
        .unwrap();
    let shaping = store.shaping_rows().unwrap();
    assert_eq!(
        (shaping[0].readiness.filled, shaping[0].readiness.total),
        (2, 7)
    );
    let overview = store.area_overview(&area.id).unwrap();
    assert_eq!(overview.recent_decisions.len(), 1);
    assert_eq!(overview.active_issues.len(), 1);
}

#[test]
fn issue_detail_contains_menus_and_children() {
    let (_d, store) = temp_store();
    let area = sisu(&store);
    let parent = store
        .create_issue(&new_issue(&area, "Ylä"), Actor::Sami)
        .unwrap();
    let mut child = new_issue(&area, "Ala");
    child.parent_id = Some(parent.id.clone());
    store.create_issue(&child, Actor::Sami).unwrap();
    store
        .create_cycle("Build A", "2026-01-01", "2026-01-14", Actor::Sami)
        .unwrap();
    store
        .add_comment(
            Some(&parent.id),
            None,
            "Hei",
            CommentKind::Note,
            Actor::Sami,
        )
        .unwrap();
    let detail = store.issue_detail(&parent.id).unwrap();
    assert_eq!(detail.children.len(), 1);
    assert_eq!(detail.comments.len(), 1);
    assert_eq!(detail.cycles.len(), 1);
    assert!(detail.parent.is_none());
}

#[test]
fn search_folds_case_and_diacritics() {
    let (_d, store) = temp_store();
    let area = sisu(&store);
    store
        .create_issue(&new_issue(&area, "Pääkäyttäjän näkymä"), Actor::Sami)
        .unwrap();
    let mut body = new_issue(&area, "Muu");
    body.description = "liittyy pääkäyttäjään".into();
    store.create_issue(&body, Actor::Sami).unwrap();
    store
        .create_project(
            &area.id,
            "Kayttaja-projekti",
            ProjectStatus::Backlog,
            None,
            None,
            None,
            Actor::Sami,
        )
        .unwrap();
    let hits = store.search("KÄYTTÄJ", 20).unwrap();
    let titles: Vec<_> = hits.iter().map(|h| h.title.as_str()).collect();
    assert_eq!(titles, ["Pääkäyttäjän näkymä", "Kayttaja-projekti", "Muu"]);
    assert!(store.search("  ", 20).unwrap().is_empty());
}

#[test]
fn cycles_validate_dates() {
    let (_d, store) = temp_store();
    assert!(store
        .create_cycle("X", "2026-01-10", "2026-01-01", Actor::Sami)
        .is_err());
    assert!(store
        .create_cycle("X", "2026-13-01", "2026-12-01", Actor::Sami)
        .is_err());
    let cycle = store
        .create_cycle("Build A", "2026-01-01", "2026-01-14", Actor::Sami)
        .unwrap();
    let day = chrono::NaiveDate::from_ymd_opt(2026, 1, 14).unwrap();
    assert_eq!(store.cycle_on(day).unwrap().map(|c| c.id), Some(cycle.id));
    assert!(store.cycle_on(day.succ_opt().unwrap()).unwrap().is_none());
}

#[test]
fn inbox_shows_only_claude_and_marks_read() {
    let (_d, store) = temp_store();
    let area = sisu(&store);
    let issue = store
        .create_issue(&new_issue(&area, "Claude"), Actor::Claude)
        .unwrap();
    store
        .add_comment(
            Some(&issue.id),
            None,
            "rivi 1\nrivi 2",
            CommentKind::Progress,
            Actor::Claude,
        )
        .unwrap();
    assert_eq!(store.unread_inbox_count().unwrap(), 2);
    let inbox = store.inbox(chrono::DateTime::UNIX_EPOCH).unwrap();
    assert_eq!(
        inbox[0].display_summary,
        "commented on SISU-1 (progress): rivi 1"
    );
    let target = store.activity_target(&inbox[0]).unwrap();
    assert_eq!(target, Some(ActivityTarget::Issue(issue.id.clone())));
    store.mark_inbox_read().unwrap();
    assert_eq!(store.unread_inbox_count().unwrap(), 0);
    let sidebar = store.sidebar().unwrap();
    assert_eq!(sidebar.areas.len(), 1);
    assert_eq!(sidebar.unread_inbox, 0);
}

#[test]
fn docs_follow_project_area() {
    let (_d, store) = temp_store();
    let area = sisu(&store);
    let other = store
        .create_area("Arkimatka", "ARK", "", "", Actor::Sami)
        .unwrap();
    let project = store
        .create_project(
            &area.id,
            "P",
            ProjectStatus::Backlog,
            None,
            None,
            None,
            Actor::Sami,
        )
        .unwrap();
    assert!(store
        .save_doc(None, None, None, "x", "", Actor::Sami)
        .is_err());
    assert!(store
        .save_doc(
            None,
            Some(&other.id),
            Some(&project.id),
            "x",
            "",
            Actor::Sami
        )
        .is_err());
    let doc = store
        .save_doc(
            None,
            None,
            Some(&project.id),
            " Otsikko ",
            "body",
            Actor::Sami,
        )
        .unwrap();
    assert_eq!(doc.title, "Otsikko");
    let moved = store
        .save_doc(
            Some(&doc.id),
            Some(&other.id),
            None,
            "Otsikko",
            "body",
            Actor::Sami,
        )
        .unwrap();
    assert_eq!(moved.project_id, None);
    assert_eq!(moved.area_id.as_deref(), Some(other.id.as_str()));
    assert_eq!(store.docs(Some(&other.id), None).unwrap().len(), 1);
}

// MARK: - Yhteiskäyttö ja muutokset

#[test]
fn two_stores_share_the_database() {
    let (dir, store) = temp_store();
    let other = Store::open(dir.path().join("paja.sqlite")).unwrap();
    let area = sisu(&store);
    other
        .create_issue(&new_issue(&area, "Toisesta"), Actor::Claude)
        .unwrap();
    assert_eq!(store.issues(None, None).unwrap().len(), 1);
}

#[test]
fn watcher_sees_writes() {
    let (dir, store) = temp_store();
    let hits = Arc::new(AtomicUsize::new(0));
    let counter = hits.clone();
    let mut watcher = ChangeWatcher::start(
        dir.path().join("paja.sqlite"),
        Duration::from_millis(20),
        move || {
            counter.fetch_add(1, Ordering::SeqCst);
        },
    );
    std::thread::sleep(Duration::from_millis(80));
    sisu(&store);
    let deadline = std::time::Instant::now() + Duration::from_secs(3);
    while hits.load(Ordering::SeqCst) == 0 && std::time::Instant::now() < deadline {
        std::thread::sleep(Duration::from_millis(20));
    }
    watcher.stop();
    assert!(hits.load(Ordering::SeqCst) >= 1);
}

#[test]
fn opens_existing_schema_without_migrating_twice() {
    let (dir, store) = temp_store();
    sisu(&store);
    drop(store);
    let reopened = Store::open(dir.path().join("paja.sqlite")).unwrap();
    assert_eq!(reopened.areas().unwrap().len(), 1);
}

// MARK: - Vanhan datan tuonti

#[test]
fn imports_legacy_fixture_once() {
    let (_d, store) = temp_store();
    let report = LegacyImport::run(&fixture(), &store).unwrap();
    assert!(!report.skipped);
    assert_eq!((report.areas, report.labels, report.issues), (4, 6, 1));
    assert_eq!((report.comments, report.docs, report.activity), (1, 1, 1));
    let keys: Vec<_> = store
        .areas()
        .unwrap()
        .into_iter()
        .map(|a| (a.key, a.icon))
        .collect();
    assert_eq!(
        keys,
        [
            ("IHM".to_string(), "brain.head.profile".to_string()),
            ("ARK".into(), "map".into()),
            ("SISU".into(), "pawprint".into()),
            ("YT".into(), "play.rectangle".into())
        ]
    );
    let issue = store.issue_by_identifier("IHM-1", false).unwrap();
    assert_eq!(issue.id, "0e032116953a3bc7");
    assert_eq!(issue.status, IssueStatus::Todo);
    assert_eq!(issue.priority, Priority::Medium);
    assert_eq!(issue.label_ids, ["73781c3d85c46a23"]);
    assert_eq!(store.unread_inbox_count().unwrap(), 0);
    assert!(LegacyImport::run(&fixture(), &store).unwrap().skipped);
}

#[test]
fn missing_legacy_file_is_skipped() {
    let (dir, store) = temp_store();
    assert!(
        LegacyImport::run(&dir.path().join("none.json"), &store)
            .unwrap()
            .skipped
    );
}

#[test]
fn models_serialize_in_camel_case() {
    let (_d, store) = temp_store();
    let area = sisu(&store);
    let mut new = new_issue(&area, "JSON");
    new.status = Some(IssueStatus::InProgress);
    new.priority = Priority::High;
    let issue = store.create_issue(&new, Actor::Sami).unwrap();
    let json = serde_json::to_value(&issue).unwrap();
    assert_eq!(json["status"], "inProgress");
    assert_eq!(json["priority"], 2);
    assert_eq!(json["identifier"], "SISU-1");
    assert!(json.get("areaKey").is_some());
}

#[test]
fn cycle_sections_group_issues() {
    let (_d, store) = temp_store();
    let area = sisu(&store);
    let today = chrono::Local::now().date_naive();
    let fmt = |d: chrono::NaiveDate| d.format("%Y-%m-%d").to_string();
    let current = store
        .create_cycle(
            "Now",
            &fmt(today - chrono::Days::new(1)),
            &fmt(today + chrono::Days::new(5)),
            Actor::Sami,
        )
        .unwrap();
    store
        .create_cycle("Old", "2000-01-01", "2000-01-02", Actor::Sami)
        .unwrap();
    let mut new = new_issue(&area, "In cycle");
    new.cycle_id = Some(current.id.clone());
    new.status = Some(IssueStatus::Done);
    store.create_issue(&new, Actor::Sami).unwrap();
    let sections = store.cycle_sections().unwrap();
    assert_eq!(sections.len(), 1);
    assert!(sections[0].is_current);
    assert_eq!((sections[0].done, sections[0].total), (1, 1));
}
