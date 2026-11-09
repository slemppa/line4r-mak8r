import Foundation

/// JSON-arvo. Kokonaisluvut pidetään erillään liukuluvuista, jotta id:t ja prioriteetit
/// kulkevat sellaisinaan.
enum JSONValue: Hashable, Sendable {
    case null
    case bool(Bool)
    case int(Int)
    case double(Double)
    case string(String)
    case array([JSONValue])
    case object([String: JSONValue])

    subscript(_ key: String) -> JSONValue? {
        if case .object(let object) = self { object[key] } else { nil }
    }

    var stringValue: String? { if case .string(let s) = self { s } else { nil } }
    var boolValue: Bool? { if case .bool(let b) = self { b } else { nil } }
    var arrayValue: [JSONValue]? { if case .array(let a) = self { a } else { nil } }
    var objectValue: [String: JSONValue]? { if case .object(let o) = self { o } else { nil } }
    var isNull: Bool { self == .null }

    var intValue: Int? {
        switch self {
        case .int(let i): i
        case .double(let d) where d.rounded() == d && abs(d) < 1e15: Int(d)
        case .string(let s): Int(s)
        default: nil
        }
    }

    // MARK: - Jäsennys ja sarjallistus

    static func parse(_ data: Data) throws -> JSONValue {
        try JSONValue(any: JSONSerialization.jsonObject(with: data, options: [.fragmentsAllowed]))
    }

    private init(any value: Any) throws {
        switch value {
        case is NSNull: self = .null
        case let number as NSNumber:
            if CFGetTypeID(number) == CFBooleanGetTypeID() {
                self = .bool(number.boolValue)
            } else if CFNumberIsFloatType(number) {
                let d = number.doubleValue
                self = d.rounded() == d && abs(d) < 1e15 ? .int(Int(d)) : .double(d)
            } else {
                self = .int(number.intValue)
            }
        case let string as String: self = .string(string)
        case let array as [Any]: self = .array(try array.map(JSONValue.init(any:)))
        case let object as [String: Any]: self = .object(try object.mapValues(JSONValue.init(any:)))
        default: throw JSONError.unsupported
        }
    }

    /// Tiivis JSON-teksti yhdellä rivillä, avaimet aakkosjärjestyksessä.
    var serialized: String {
        var out = ""
        write(to: &out)
        return out
    }

    private func write(to out: inout String) {
        switch self {
        case .null: out += "null"
        case .bool(let b): out += b ? "true" : "false"
        case .int(let i): out += String(i)
        case .double(let d): out += d.isFinite ? String(d) : "null"
        case .string(let s): JSONValue.writeString(s, to: &out)
        case .array(let array):
            out += "["
            for (index, element) in array.enumerated() {
                if index > 0 { out += "," }
                element.write(to: &out)
            }
            out += "]"
        case .object(let object):
            out += "{"
            for (index, key) in object.keys.sorted().enumerated() {
                if index > 0 { out += "," }
                JSONValue.writeString(key, to: &out)
                out += ":"
                object[key]!.write(to: &out)
            }
            out += "}"
        }
    }

    private static func writeString(_ s: String, to out: inout String) {
        out += "\""
        for scalar in s.unicodeScalars {
            switch scalar {
            case "\"": out += "\\\""
            case "\\": out += "\\\\"
            case "\n": out += "\\n"
            case "\r": out += "\\r"
            case "\t": out += "\\t"
            case let c where c.value < 0x20 || c.value == 0x2028 || c.value == 0x2029:
                out += String(format: "\\u%04x", c.value)
            default: out.unicodeScalars.append(scalar)
            }
        }
        out += "\""
    }
}

enum JSONError: Error { case unsupported }

extension JSONValue: ExpressibleByStringLiteral, ExpressibleByIntegerLiteral, ExpressibleByBooleanLiteral,
    ExpressibleByArrayLiteral, ExpressibleByDictionaryLiteral, ExpressibleByNilLiteral, ExpressibleByFloatLiteral {
    init(stringLiteral value: String) { self = .string(value) }
    init(integerLiteral value: Int) { self = .int(value) }
    init(floatLiteral value: Double) { self = .double(value) }
    init(booleanLiteral value: Bool) { self = .bool(value) }
    init(arrayLiteral elements: JSONValue...) { self = .array(elements) }
    init(dictionaryLiteral elements: (String, JSONValue)...) {
        self = .object(Dictionary(elements, uniquingKeysWith: { _, last in last }))
    }
    init(nilLiteral: ()) { self = .null }
}

// MARK: - MCP-palvelin

/// MCP:n JSON-RPC-käsittelijä. Yksi pyyntö sisään, vastaus ulos (ilmoituksiin ei vastata).
struct MCPServer: Sendable {
    static let protocolVersion = "2025-06-18"
    static let instructions = """
        Line4r on käyttäjän paikallinen projekti- ja issue-hallinta (kuten Linear). Alueet (esim. SISU) sisältävät \
        projekteja ja issueita; issueihin viitataan tunnuksilla kuten "SISU-12". Aloita list_areas tai \
        get_area_overview. Listat ovat tiiviitä; hae yksityiskohdat get_issue- tai get_project-työkalulla. \
        Poisto on arkistointi. Vastaa käyttäjälle suomeksi, jos hän kirjoittaa suomeksi.
        """

    let tools: ToolRegistry

    func handle(_ message: JSONValue) -> JSONValue? {
        guard case .object = message, let method = message["method"]?.stringValue else {
            // Vastaus- tai roskaviesti: jos id on mukana, kerro virheestä.
            guard let id = message["id"], !id.isNull else { return nil }
            return Self.error(id: id, code: -32600, message: "Virheellinen pyyntö")
        }
        guard let id = message["id"], !id.isNull else { return nil } // ilmoitus
        let params = message["params"] ?? .object([:])

        switch method {
        case "initialize":
            let result: JSONValue = [
                "protocolVersion": .string(Self.protocolVersion),
                "capabilities": ["tools": [:]],
                "serverInfo": ["name": "line4r", "version": "2.0.0"],
                "instructions": .string(Self.instructions),
            ]
            return Self.result(id: id, result)
        case "ping":
            return Self.result(id: id, [:])
        case "tools/list":
            let list = tools.definitions.map { tool -> JSONValue in
                ["name": .string(tool.name), "description": .string(tool.description), "inputSchema": tool.inputSchema]
            }
            return Self.result(id: id, ["tools": .array(list)])
        case "tools/call":
            guard let name = params["name"]?.stringValue else {
                return Self.error(id: id, code: -32602, message: "Työkalun nimi puuttuu")
            }
            let arguments = params["arguments"] ?? .object([:])
            do {
                let text = try tools.call(name, arguments)
                return Self.result(id: id, ["content": [["type": "text", "text": .string(text)]]])
            } catch {
                let text = String(describing: error)
                return Self.result(id: id, ["content": [["type": "text", "text": .string(text)]], "isError": true])
            }
        default:
            return Self.error(id: id, code: -32601, message: "Tuntematon metodi: \(method)")
        }
    }

    /// Käsittelee yhden stdin-rivin. Tyhjä rivi ja ilmoitukset → `nil`.
    func handleLine(_ line: String) -> String? {
        let trimmed = line.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return nil }
        guard let message = try? JSONValue.parse(Data(trimmed.utf8)) else {
            return Self.error(id: .null, code: -32700, message: "JSON-jäsennys epäonnistui").serialized
        }
        return handle(message)?.serialized
    }

    static func result(id: JSONValue, _ result: JSONValue) -> JSONValue {
        ["jsonrpc": "2.0", "id": id, "result": result]
    }

    static func error(id: JSONValue, code: Int, message: String) -> JSONValue {
        ["jsonrpc": "2.0", "id": id, "error": ["code": .int(code), "message": .string(message)]]
    }
}
