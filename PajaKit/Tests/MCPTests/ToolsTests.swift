import Foundation
import Testing
@testable import PajaCore
@testable import paja_mcp

private final class BundleToken {}

private func tempPath(_ name: String = "paja.sqlite") -> String {
    FileManager.default.temporaryDirectory
        .appendingPathComponent("paja-mcp-tests-\(UUID().uuidString)")
        .appendingPathComponent(name).path
}

/// Testeissä oma notifikaationimi, jotta oikea sovellus ei herää.
private func makeStore(path: String = tempPath()) throws -> Store {
    try Store(path: path, notificationName: "com.paja.test.\(UUID().uuidString)")
}

private func parse(_ text: String) throws -> JSONValue {
    try JSONValue.parse(Data(text.utf8))
}

@Suite struct ToolsTests {
    private func setUp() throws -> (Store, ToolRegistry, Area) {
        let store = try makeStore()
        let area = try store.createArea(name: "Sisu", key: "SISU", icon: "pawprint", by: .sami)
        return (store, ToolRegistry(store: store), area)
    }

    @Test func listsAllToolsWithSchemas() throws {
        let (_, tools, _) = try setUp()
        let names = tools.definitions.map(\.name)
        #expect(Set(names) == [
            "list_areas", "get_area_overview", "create_area", "update_area",
            "list_projects", "get_project", "create_project", "update_project", "save_brief",
            "list_issues", "get_issue", "create_issue", "update_issue", "archive_issue",
            "add_comment", "list_labels", "create_label", "list_cycles", "create_cycle", "search",
        ])
        #expect(names.count == 20)
        for tool in tools.definitions {
            #expect(!tool.description.isEmpty, "\(tool.name) ilman kuvausta")
            #expect(!tool.description.unicodeScalars.contains { $0.properties.isEmojiPresentation },
                    "\(tool.name): emoji kuvauksessa")
            #expect(tool.inputSchema["type"]?.stringValue == "object", "\(tool.name) skeema")
            #expect(tool.inputSchema["properties"]?.objectValue != nil, "\(tool.name) properties")
        }
    }

    /// Jokaisen työkalun inputSchema on validia JSON Schemaa: `type` on yksi sallittu tyyppinimi
    /// (ei lista eikä objekti), objekteilla on `properties`, listoilla `items`, ja `required` viittaa
    /// olemassa oleviin kenttiin. Claude Code hylkää muuten koko työkalun.
    @Test func everyInputSchemaIsValidJSONSchema() throws {
        let (_, tools, _) = try setUp()
        for tool in tools.definitions {
            var problems: [String] = []
            validateSchema(tool.inputSchema, path: tool.name, problems: &problems)
            #expect(tool.inputSchema["type"]?.stringValue == "object", "\(tool.name): juuren tyyppi")
            #expect(problems.isEmpty, "\(problems.joined(separator: "; "))")
        }
    }

    @Test func schemaValidatorRejectsBrokenSchemas() {
        let broken: [JSONValue] = [
            ["type": ["type": "array", "items": "string"]],
            ["type": ["string", "null"]],
            ["type": "array"],
            ["type": "array", "items": "string"],
            ["type": "object"],
            ["type": "object", "properties": [:], "required": ["x"]],
            ["type": "text"],
            ["description": "ei tyyppiä"],
            ["anyOf": []],
        ]
        for schema in broken {
            var problems: [String] = []
            validateSchema(schema, path: "x", problems: &problems)
            #expect(!problems.isEmpty, "\(schema.serialized) pitäisi hylätä")
        }
        var problems: [String] = []
        validateSchema(["anyOf": [["type": "string"], ["type": "null"]], "description": "ok"],
                       path: "x", problems: &problems)
        #expect(problems.isEmpty)
    }

    @Test func getIssueReturnsBriefSummaryNotFullBrief() throws {
        let (store, tools, area) = try setUp()
        let filler = String(repeating: "Pitkää scope-tekstiä. ", count: 140)
        let brief = """
            ## Ongelma
            Siilit eivät löydä pesäänsä.

            ## Scope
            \(filler)

            ## Valmis kun
            Siili löytää kotiin.
            """
        #expect(brief.count >= 3000)
        let project = try store.createProject(areaId: area.id, name: "Siilikoti", brief: brief, by: .sami)
        let issue = try store.createIssue(areaId: area.id, title: "Kartta", projectId: project.id, by: .sami)

        let text = try tools.call("get_issue", ["id": .string(issue.identifier.lowercased())])
        #expect(text.count < 2000)
        #expect(text.contains("Siilit eivät löydä pesäänsä."))
        #expect(!text.contains("Pitkää scope-tekstiä"))
        let json = try parse(text)
        #expect(json["id"]?.stringValue == "SISU-1")
        #expect(json["project"]?.stringValue == "Siilikoti")
    }

    @Test func getIssueIncludesSubIssuesAndComments() throws {
        let (store, tools, area) = try setUp()
        let parent = try store.createIssue(areaId: area.id, title: "Yläissue", by: .sami)
        _ = try store.createIssue(areaId: area.id, title: "Ali", parentId: parent.id, by: .sami)
        try store.addComment(issueId: parent.id, projectId: nil, body: "Hyvä alku", by: .sami)
        let json = try parse(tools.call("get_issue", ["id": "SISU-1"]))
        #expect(json["subIssues"]?.arrayValue?.first?["id"]?.stringValue == "SISU-2")
        #expect(json["comments"]?.arrayValue?.first?["body"]?.stringValue == "Hyvä alku")
    }

    @Test func listIssuesIsCompact() throws {
        let (store, tools, area) = try setUp()
        try store.createIssue(areaId: area.id, title: "Eka", description: String(repeating: "x", count: 500),
                              status: .todo, priority: .high, by: .sami)
        try store.createIssue(areaId: area.id, title: "Toka", status: .done, by: .sami)

        let rows = try #require(parse(tools.call("list_issues", ["area": "sisu"])).arrayValue)
        #expect(rows.count == 2)
        for row in rows {
            #expect(Set(try #require(row.objectValue).keys) == ["id", "title", "status", "priority"])
        }
        let todo = try #require(parse(tools.call("list_issues", ["status": "todo"])).arrayValue)
        #expect(todo.map { $0["title"]?.stringValue } == ["Eka"])
        #expect(todo.first?["priority"]?.intValue == 2)
        let limited = try #require(parse(tools.call("list_issues", ["limit": 1])).arrayValue)
        #expect(limited.count == 1)
    }

    @Test func writesAreAttributedToClaude() throws {
        let (store, tools, _) = try setUp()
        let created = try parse(tools.call("create_issue", ["area": "Sisu", "title": "Clauden issue"]))
        #expect(created["id"]?.stringValue == "SISU-1")
        _ = try tools.call("add_comment", ["issue": "SISU-1", "body": "Huomio"])
        _ = try tools.call("update_issue", ["id": "SISU-1", "status": "inProgress", "priority": "urgent"])

        let issue = try store.issue(identifier: "SISU-1")
        #expect(issue.status == .inProgress)
        #expect(issue.priority == .urgent)
        let comments = try store.comments(issueId: issue.id)
        #expect(comments.map(\.author) == [.claude])
        let activity = try store.read { db in try db.query("SELECT actor FROM activity WHERE entityType <> 'area'") }
        #expect(!activity.isEmpty)
        #expect(activity.allSatisfy { ($0["actor"] as String?) == "claude" })
    }

    @Test func unknownIssueReturnsIsError() throws {
        let (_, tools, _) = try setUp()
        #expect(throws: StoreError.notFound("Issueta SISU-999 ei löydy")) {
            try tools.call("get_issue", ["id": "SISU-999"])
        }
        let server = MCPServer(tools: tools)
        let response = try #require(server.handle(.object([
            "jsonrpc": "2.0", "id": 7, "method": "tools/call",
            "params": ["name": "get_issue", "arguments": ["id": "sisu-999"]],
        ])))
        #expect(response["id"]?.intValue == 7)
        #expect(response["result"]?["isError"]?.boolValue == true)
        #expect(response["result"]?["content"]?.arrayValue?.first?["text"]?.stringValue == "Issueta SISU-999 ei löydy")
    }

    @Test func addDecisionAppearsInOverview() throws {
        let (store, tools, area) = try setUp()
        try store.createProject(areaId: area.id, name: "Talvipesä", status: .inProgress, by: .sami)
        _ = try tools.call("add_comment", ["project": "talvipesä", "area": "SISU",
                                           "body": "Päätetään käyttää lehtiä", "kind": "decision"])
        let overview = try parse(tools.call("get_area_overview", ["area": "sisu"]))
        let decisions = try #require(overview["recentDecisions"]?.arrayValue)
        #expect(decisions.first?["body"]?.stringValue == "Päätetään käyttää lehtiä")
        #expect(overview["activeProjects"]?.arrayValue?.first?["name"]?.stringValue == "Talvipesä")

        let project = try parse(tools.call("get_project", ["project": "Talvipesä"]))
        #expect(project["decisions"]?.arrayValue?.first?["body"]?.stringValue == "Päätetään käyttää lehtiä")
    }

    @Test func projectsAndBrief() throws {
        let (store, tools, area) = try setUp()
        let created = try parse(tools.call("create_project", ["area": "SISU", "name": "Pesä", "appetite": "2 vk"]))
        let id = try #require(created["id"]?.stringValue)
        try store.createIssue(areaId: area.id, title: "A", status: .done, projectId: id, by: .sami)
        try store.createIssue(areaId: area.id, title: "B", projectId: id, by: .sami)

        let rows = try #require(parse(tools.call("list_projects", [:])).arrayValue)
        #expect(rows.first?["progress"]?.stringValue == "1/2")
        #expect(rows.first?["area"]?.stringValue == "SISU")

        _ = try tools.call("save_brief", ["project": "pesä", "markdown": "## Ongelma\nKylmä"])
        #expect(try store.project(id: id).brief == "## Ongelma\nKylmä")
        _ = try tools.call("update_project", ["project": .string(id), "status": "shaping", "appetite": .null])
        let project = try store.project(id: id)
        #expect(project.status == .shaping)
        #expect(project.appetite == nil)
        #expect(try parse(tools.call("list_projects", ["status": "shaping"])).arrayValue?.count == 1)
    }

    @Test func issueRelationsByName() throws {
        let (store, tools, _) = try setUp()
        _ = try tools.call("create_project", ["area": "SISU", "name": "Pesä"])
        _ = try tools.call("create_label", ["name": "Bugi"])
        _ = try tools.call("create_cycle", ["name": "Build A", "startsOn": "2026-11-01", "endsOn": "2026-11-21"])
        _ = try tools.call("create_issue", ["area": "SISU", "title": "Isä"])
        _ = try tools.call("create_issue", [
            "area": "SISU", "title": "Lapsi", "project": "Pesä", "cycle": "Build A", "parent": "SISU-1",
            "labels": ["bugi"], "priority": 3, "status": "todo", "dueDate": "2026-12-01",
        ])
        let child = try store.issue(identifier: "SISU-2")
        #expect(child.parentId == (try store.issue(identifier: "SISU-1")).id)
        #expect(child.projectId != nil && child.cycleId != nil)
        #expect(child.labelIds.count == 1)
        #expect(child.priority == .medium)

        let inCycle = try #require(parse(tools.call("list_issues", ["cycle": "build a"])).arrayValue)
        #expect(inCycle.map { $0["id"]?.stringValue } == ["SISU-2"])
        _ = try tools.call("update_issue", ["id": "SISU-2", "project": .null, "labels": [], "dueDate": .null])
        let cleared = try store.issue(identifier: "SISU-2")
        #expect(cleared.projectId == nil && cleared.labelIds.isEmpty && cleared.dueDate == nil)

        _ = try tools.call("archive_issue", ["id": "SISU-2"])
        #expect(try parse(tools.call("list_issues", [:])).arrayValue?.count == 1)
        #expect(try parse(tools.call("list_labels", [:])).arrayValue?.first?["name"]?.stringValue == "Bugi")
        #expect(try parse(tools.call("list_cycles", [:])).arrayValue?.first?["name"]?.stringValue == "Build A")
    }

    @Test func areasAndSearch() throws {
        let (store, tools, area) = try setUp()
        _ = try tools.call("create_area", ["name": "Koti", "key": "koti"])
        _ = try tools.call("update_area", ["area": "Koti", "name": "Kotityöt"])
        try store.createIssue(areaId: area.id, title: "Pääsiäinen", status: .todo, by: .sami)
        let areas = try #require(parse(tools.call("list_areas", [:])).arrayValue)
        #expect(areas.map { $0["key"]?.stringValue } == ["SISU", "KOTI"])
        #expect(areas.first?["openIssues"]?.intValue == 1)
        #expect(areas.last?["name"]?.stringValue == "Kotityöt")
        #expect(areas.first?["icon"]?.stringValue == "pawprint")
        #expect(areas.last?["icon"]?.stringValue == "square.grid.2x2")

        let hits = try #require(parse(tools.call("search", ["query": "PÄÄSIÄINEN"])).arrayValue)
        #expect(hits.first?["id"]?.stringValue == "SISU-1")
        #expect(throws: StoreError.notFound("Aluetta XYZ ei löydy")) { try tools.call("list_issues", ["area": "xyz"]) }
    }

    @Test func freshPathCreatesDatabase() throws {
        let path = tempPath()
        #expect(!FileManager.default.fileExists(atPath: path))
        let tools = ToolRegistry(store: try makeStore(path: path))
        #expect(FileManager.default.fileExists(atPath: path))
        #expect(try tools.call("list_areas", [:]) == "[]")
        #expect(try tools.call("list_projects", [:]) == "[]")
        #expect(try tools.call("list_issues", [:]) == "[]")
    }

    @Test func protocolHandshake() throws {
        let (_, tools, _) = try setUp()
        let server = MCPServer(tools: tools)
        let initialize = try #require(server.handle(.object([
            "jsonrpc": "2.0", "id": 1, "method": "initialize",
            "params": ["protocolVersion": "2025-06-18", "capabilities": [:]],
        ])))
        #expect(initialize["result"]?["protocolVersion"]?.stringValue == "2025-06-18")
        #expect(initialize["result"]?["capabilities"]?["tools"] != nil)
        #expect(server.handle(.object(["jsonrpc": "2.0", "method": "notifications/initialized"])) == nil)
        let unknown = try #require(server.handle(.object(["jsonrpc": "2.0", "id": "a", "method": "nope"])))
        #expect(unknown["error"]?["code"]?.intValue == -32601)
        #expect(unknown["id"]?.stringValue == "a")
    }

    @Test func stdioRoundTrip() throws {
        let binary = Bundle(for: BundleToken.self).bundleURL.deletingLastPathComponent()
            .appendingPathComponent("paja-mcp")
        try #require(FileManager.default.isExecutableFile(atPath: binary.path), "binääriä ei löydy: \(binary.path)")

        let process = Process()
        process.executableURL = binary
        var env = ProcessInfo.processInfo.environment
        env["PAJA_DB"] = tempPath()
        env["PAJA_NOTIFY"] = "com.paja.test.\(UUID().uuidString)"
        process.environment = env
        let input = Pipe(), output = Pipe()
        process.standardInput = input
        process.standardOutput = output
        try process.run()

        let requests = """
            {"jsonrpc":"2.0","id":1,"method":"initialize","params":{"protocolVersion":"2025-06-18","capabilities":{},"clientInfo":{"name":"t","version":"1"}}}
            {"jsonrpc":"2.0","method":"notifications/initialized"}
            {"jsonrpc":"2.0","id":2,"method":"tools/list"}

            """
        input.fileHandleForWriting.write(Data(requests.utf8))
        try input.fileHandleForWriting.close()

        let data = output.fileHandleForReading.readDataToEndOfFile()
        process.waitUntilExit()
        #expect(process.terminationStatus == 0)
        let lines = String(decoding: data, as: UTF8.self).split(separator: "\n")
        #expect(lines.count == 2)
        let first = try JSONValue.parse(Data(lines[0].utf8))
        let second = try JSONValue.parse(Data(lines[1].utf8))
        #expect(first["id"]?.intValue == 1)
        #expect(first["result"]?["protocolVersion"]?.stringValue == "2025-06-18")
        #expect(second["id"]?.intValue == 2)
        #expect(second["result"]?["tools"]?.arrayValue?.count == 20)
    }
}

/// Tarkistaa JSON Schema -solmun rakenteen ja kerää ongelmat polkuineen.
private func validateSchema(_ schema: JSONValue, path: String, problems: inout [String]) {
    guard let node = schema.objectValue else {
        problems.append("\(path): skeeman pitää olla objekti")
        return
    }
    let allowed: Set<String> = ["object", "array", "string", "integer", "number", "boolean", "null"]
    if let description = node["description"], description.stringValue == nil {
        problems.append("\(path): description ei ole teksti")
    }
    if let anyOf = node["anyOf"] {
        guard let options = anyOf.arrayValue, !options.isEmpty else {
            problems.append("\(path): anyOf pitää olla ei-tyhjä lista")
            return
        }
        for (index, option) in options.enumerated() {
            validateSchema(option, path: "\(path).anyOf[\(index)]", problems: &problems)
        }
        return
    }
    guard let typeValue = node["type"] else {
        problems.append("\(path): type tai anyOf puuttuu")
        return
    }
    guard let type = typeValue.stringValue, allowed.contains(type) else {
        problems.append("\(path): type ei ole sallittu tyyppinimi: \(typeValue.serialized)")
        return
    }
    switch type {
    case "array":
        guard let items = node["items"] else {
            problems.append("\(path): array ilman items-skeemaa")
            return
        }
        validateSchema(items, path: "\(path).items", problems: &problems)
    case "object":
        guard let properties = node["properties"]?.objectValue else {
            problems.append("\(path): object ilman properties-objektia")
            return
        }
        for (key, value) in properties {
            validateSchema(value, path: "\(path).\(key)", problems: &problems)
        }
        if let required = node["required"] {
            guard let names = required.arrayValue?.compactMap(\.stringValue),
                  names.count == required.arrayValue?.count else {
                problems.append("\(path): required pitää olla tekstilista")
                return
            }
            for name in names where properties[name] == nil {
                problems.append("\(path): required-kenttää \(name) ei ole properties-objektissa")
            }
        }
    default:
        break
    }
}
