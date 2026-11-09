// paja-mcp: stdio JSON-RPC MCP -palvelin Paja-tietokannalle.
// Yksi JSON-viesti per rivi. Tietokantapolku ympäristömuuttujasta PAJA_DB tai oletus.
import Foundation
import PajaCore

let environment = ProcessInfo.processInfo.environment
let path = environment["PAJA_DB"].flatMap { $0.isEmpty ? nil : $0 } ?? Store.defaultPath()
let notificationName = environment["PAJA_NOTIFY"].flatMap { $0.isEmpty ? nil : $0 } ?? Store.changeNotification

let store: Store
do {
    store = try Store(path: path, notificationName: notificationName)
} catch {
    FileHandle.standardError.write(Data("paja-mcp: tietokannan \(path) avaus epäonnistui: \(error)\n".utf8))
    exit(1)
}

let server = MCPServer(tools: ToolRegistry(store: store))
let stdout = FileHandle.standardOutput

// Rivit käsitellään järjestyksessä; kun stdin sulkeutuu, kaikki luetut pyynnöt on jo vastattu.
while let line = readLine(strippingNewline: true) {
    if let response = server.handleLine(line) {
        stdout.write(Data((response + "\n").utf8))
    }
}
exit(0)
