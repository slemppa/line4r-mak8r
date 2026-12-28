use std::io::Write;
use std::process::{Command, Stdio};

use paja_core::{Actor, CommentKind, Store};
use paja_mcp::{McpServer, ToolRegistry};
use serde_json::{json, Value};

fn server() -> (tempfile::TempDir, McpServer) {
    let dir = tempfile::tempdir().unwrap();
    let store = Store::open(dir.path().join("paja.sqlite")).unwrap();
    store
        .create_area("Sisu the Hedgehog", "SISU", "", "pawprint", Actor::Sami)
        .unwrap();
    (
        dir,
        McpServer {
            tools: ToolRegistry::new(store),
        },
    )
}

fn call(server: &McpServer, name: &str, args: Value) -> Result<Value, String> {
    let text = server.tools.call(name, &args).map_err(|e| e.to_string())?;
    Ok(serde_json::from_str(&text).unwrap())
}

#[test]
fn lists_all_tools_with_schemas() {
    let (_d, server) = server();
    let names: Vec<&str> = server.tools.definitions().iter().map(|t| t.name).collect();
    assert_eq!(names.len(), 20);
    for def in server.tools.definitions() {
        assert_eq!(def.input_schema["type"], "object", "{}", def.name);
        assert!(def.input_schema["properties"].is_object());
        if let Some(required) = def.input_schema["required"].as_array() {
            for r in required {
                assert!(
                    def.input_schema["properties"]
                        .get(r.as_str().unwrap())
                        .is_some(),
                    "{}: {r}",
                    def.name
                );
            }
        }
    }
}

#[test]
fn writes_are_attributed_to_claude_and_compact() {
    let (_d, server) = server();
    let created = call(
        &server,
        "create_issue",
        json!({"area": "sisu", "title": "Siili", "priority": "high", "status": "in_progress"}),
    )
    .unwrap();
    assert_eq!(
        created,
        json!({"id": "SISU-1", "title": "Siili", "status": "inProgress", "priority": 2})
    );
    let inbox = server.tools.store.inbox(chrono_epoch()).unwrap();
    assert!(inbox.iter().all(|i| i.actor == Actor::Claude));
    let list = call(&server, "list_issues", json!({"area": "Sisu the Hedgehog"})).unwrap();
    assert_eq!(list.as_array().unwrap().len(), 1);
}

fn chrono_epoch() -> chrono::DateTime<chrono::Utc> {
    chrono::DateTime::UNIX_EPOCH
}

#[test]
fn unknown_issue_is_an_error() {
    let (_d, server) = server();
    assert_eq!(
        call(&server, "get_issue", json!({"id": "SISU-999"})).unwrap_err(),
        "Issue SISU-999 not found"
    );
    let response = server.handle(&json!({"jsonrpc": "2.0", "id": 1, "method": "tools/call", "params": {"name": "get_issue", "arguments": {"id": "SISU-999"}}})).unwrap();
    assert_eq!(response["result"]["isError"], true);
}

#[test]
fn projects_brief_and_issue_details() {
    let (_d, server) = server();
    let project = call(
        &server,
        "create_project",
        json!({"area": "SISU", "name": "Peli", "status": "shaping"}),
    )
    .unwrap();
    assert_eq!(project["status"], "shaping");
    let saved = call(
        &server,
        "save_brief",
        json!({"project": "peli", "markdown": "## Problem\nSiili eksyy\n## Done when\nKartta"}),
    )
    .unwrap();
    assert_eq!(saved["readiness"], "2/7");
    call(
        &server,
        "create_issue",
        json!({"area": "SISU", "title": "Ylä", "project": "Peli"}),
    )
    .unwrap();
    call(
        &server,
        "create_issue",
        json!({"area": "SISU", "title": "Ala", "parent": "SISU-1"}),
    )
    .unwrap();
    call(
        &server,
        "add_comment",
        json!({"issue": "SISU-1", "body": "Päätös", "kind": "decision"}),
    )
    .unwrap();
    let issue = call(&server, "get_issue", json!({"id": "sisu-1"})).unwrap();
    assert_eq!(issue["project"], "Peli");
    assert_eq!(issue["subIssues"][0]["id"], "SISU-2");
    assert_eq!(issue["comments"][0]["kind"], "decision");
    assert_eq!(issue["brief"], "Problem: Siili eksyy\n\nDone when: Kartta");
    assert!(issue.get("description").is_none());
    let detail = call(&server, "get_project", json!({"project": "Peli"})).unwrap();
    assert_eq!(detail["decisions"][0]["on"], "SISU-1");
    let overview = call(&server, "get_area_overview", json!({"area": "SISU"})).unwrap();
    assert_eq!(overview["recentDecisions"][0]["on"], "SISU-1");
    let updated = call(
        &server,
        "update_project",
        json!({"project": "Peli", "appetite": "2 weeks", "targetDate": null}),
    )
    .unwrap();
    assert_eq!(updated["appetite"], "2 weeks");
}

#[test]
fn relations_by_name_and_clearing() {
    let (_d, server) = server();
    call(
        &server,
        "create_label",
        json!({"name": "Bug", "color": "#f00"}),
    )
    .unwrap();
    call(
        &server,
        "create_cycle",
        json!({"name": "Build A", "startsOn": "2026-01-01", "endsOn": "2026-01-14"}),
    )
    .unwrap();
    call(&server, "create_issue", json!({"area": "SISU", "title": "X", "labels": ["bug"], "cycle": "build a", "dueDate": "2026-02-01"})).unwrap();
    let issue = call(&server, "get_issue", json!({"id": "SISU-1"})).unwrap();
    assert_eq!(issue["labels"], json!(["Bug"]));
    assert_eq!(issue["cycle"], "Build A");
    call(
        &server,
        "update_issue",
        json!({"id": "SISU-1", "cycle": null, "dueDate": "", "labels": []}),
    )
    .unwrap();
    let issue = call(&server, "get_issue", json!({"id": "SISU-1"})).unwrap();
    assert!(
        issue.get("cycle").is_none()
            && issue.get("dueDate").is_none()
            && issue.get("labels").is_none()
    );
    assert!(call(
        &server,
        "update_issue",
        json!({"id": "SISU-1", "priority": 9})
    )
    .is_err());
    assert!(call(
        &server,
        "create_issue",
        json!({"area": "SISU", "title": "Y", "dueDate": "1.2.2026"})
    )
    .is_err());
    let archived = call(&server, "archive_issue", json!({"id": "SISU-1"})).unwrap();
    assert_eq!(archived["archived"], true);
}

#[test]
fn areas_and_search() {
    let (_d, server) = server();
    call(
        &server,
        "create_area",
        json!({"name": "YouTube", "key": "yt"}),
    )
    .unwrap();
    let areas = call(&server, "list_areas", json!({})).unwrap();
    assert_eq!(
        areas[1],
        json!({"key": "YT", "name": "YouTube", "icon": "square.grid.2x2", "openIssues": 0, "activeProjects": 0})
    );
    call(
        &server,
        "create_issue",
        json!({"area": "YT", "title": "Pääsiäisvideo"}),
    )
    .unwrap();
    let hits = call(&server, "search", json!({"query": "paasiais"})).unwrap();
    assert_eq!(
        hits[0],
        json!({"kind": "issue", "id": "YT-1", "title": "Pääsiäisvideo"})
    );
}

#[test]
fn protocol_handshake() {
    let (_d, server) = server();
    let init = server
        .handle(&json!({"jsonrpc": "2.0", "id": 1, "method": "initialize", "params": {}}))
        .unwrap();
    assert_eq!(init["result"]["protocolVersion"], "2025-06-18");
    assert_eq!(init["result"]["serverInfo"]["name"], "paja");
    assert!(server
        .handle(&json!({"jsonrpc": "2.0", "method": "notifications/initialized"}))
        .is_none());
    let unknown = server
        .handle(&json!({"jsonrpc": "2.0", "id": 2, "method": "nope"}))
        .unwrap();
    assert_eq!(unknown["error"]["code"], -32601);
    assert!(server.handle_line("{bad").unwrap().contains("-32700"));
    assert!(server.handle_line("   ").is_none());
}

#[test]
fn stdio_round_trip() {
    let dir = tempfile::tempdir().unwrap();
    let path = dir.path().join("fresh").join("paja.sqlite");
    let mut child = Command::new(env!("CARGO_BIN_EXE_paja-mcp"))
        .env("PAJA_DB", &path)
        .stdin(Stdio::piped())
        .stdout(Stdio::piped())
        .spawn()
        .unwrap();
    let mut stdin = child.stdin.take().unwrap();
    writeln!(
        stdin,
        r#"{{"jsonrpc":"2.0","id":1,"method":"initialize","params":{{}}}}"#
    )
    .unwrap();
    writeln!(
        stdin,
        r#"{{"jsonrpc":"2.0","method":"notifications/initialized"}}"#
    )
    .unwrap();
    writeln!(stdin, r#"{{"jsonrpc":"2.0","id":2,"method":"tools/call","params":{{"name":"create_area","arguments":{{"name":"Uusi","key":"UU"}}}}}}"#).unwrap();
    drop(stdin);
    let output = child.wait_with_output().unwrap();
    let lines: Vec<Value> = String::from_utf8(output.stdout)
        .unwrap()
        .lines()
        .map(|l| serde_json::from_str(l).unwrap())
        .collect();
    assert_eq!(lines.len(), 2);
    assert_eq!(
        lines[1]["result"]["content"][0]["text"],
        r#"{"icon":"square.grid.2x2","key":"UU","name":"Uusi"}"#
    );
    assert!(path.exists());
}

#[test]
fn comments_name_the_author_as_user_or_claude() {
    let (dir, server) = server();
    call(
        &server,
        "create_issue",
        json!({"area": "SISU", "title": "Eka"}),
    )
    .unwrap();
    // Käyttäjän kommentti tulee sovelluksesta, ei MCP:n kautta.
    let app = Store::open(dir.path().join("paja.sqlite")).unwrap();
    let issue = app.issue_by_identifier("SISU-1", false).unwrap();
    app.add_comment(
        Some(&issue.id),
        None,
        "Oma",
        CommentKind::Decision,
        Actor::Sami,
    )
    .unwrap();
    call(
        &server,
        "add_comment",
        json!({"issue": "SISU-1", "body": "Clauden"}),
    )
    .unwrap();
    let comments = call(&server, "get_issue", json!({"id": "SISU-1"})).unwrap()["comments"].clone();
    let author = |body: &str| {
        let all = comments.as_array().unwrap();
        all.iter().find(|c| c["body"] == body).unwrap()["author"].clone()
    };
    assert_eq!(author("Oma"), "user");
    assert_eq!(author("Clauden"), "claude");
}
