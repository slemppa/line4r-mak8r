// paja-mcp: stdio JSON-RPC MCP -palvelin Paja-tietokannalle.
// Yksi JSON-viesti per rivi. Tietokantapolku ympäristömuuttujasta PAJA_DB tai oletus.
use std::io::{BufRead, Write};

use paja_core::Store;
use paja_mcp::{McpServer, ToolRegistry};

fn main() {
    let path = Store::path_from_env();
    let store = match Store::open(&path) {
        Ok(store) => store,
        Err(error) => {
            eprintln!(
                "paja-mcp: couldn’t open database {}: {error}",
                path.display()
            );
            std::process::exit(1);
        }
    };
    let server = McpServer {
        tools: ToolRegistry::new(store),
    };
    let stdin = std::io::stdin();
    let mut stdout = std::io::stdout().lock();
    // Rivit käsitellään järjestyksessä; kun stdin sulkeutuu, kaikki luetut pyynnöt on jo vastattu.
    for line in stdin.lock().lines() {
        let Ok(line) = line else { break };
        if let Some(response) = server.handle_line(&line) {
            if writeln!(stdout, "{response}")
                .and_then(|_| stdout.flush())
                .is_err()
            {
                break;
            }
        }
    }
}
