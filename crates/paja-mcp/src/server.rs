use serde_json::{json, Value};

use crate::json::serialize;
use crate::tools::ToolRegistry;

pub const PROTOCOL_VERSION: &str = "2025-06-18";
pub const INSTRUCTIONS: &str = "Paja is the user's local project and issue tracker (like Linear). Areas (e.g. SISU) contain \
projects and issues; issues are referred to by identifiers like \"SISU-12\". Start with list_areas or \
get_area_overview. Lists are compact; fetch details with get_issue or get_project. \
Deleting means archiving. Reply in the user's language.";

/// MCP:n JSON-RPC-käsittelijä. Yksi pyyntö sisään, vastaus ulos (ilmoituksiin ei vastata).
pub struct McpServer {
    pub tools: ToolRegistry,
}

impl McpServer {
    pub fn handle(&self, message: &Value) -> Option<Value> {
        let id = message.get("id").filter(|id| !id.is_null()).cloned();
        let Some(method) = message
            .as_object()
            .and_then(|o| o.get("method"))
            .and_then(Value::as_str)
        else {
            // Vastaus- tai roskaviesti: jos id on mukana, kerro virheestä.
            return id.map(|id| error(id, -32600, "Invalid request"));
        };
        let id = id?; // ilmoitus
        let empty = json!({});
        let params = message.get("params").unwrap_or(&empty);

        Some(match method {
            "initialize" => result(
                id,
                json!({
                    "protocolVersion": PROTOCOL_VERSION,
                    "capabilities": {"tools": {}},
                    "serverInfo": {"name": "paja", "version": env!("CARGO_PKG_VERSION")},
                    "instructions": INSTRUCTIONS,
                }),
            ),
            "ping" => result(id, json!({})),
            "tools/list" => {
                let list: Vec<Value> = self
                    .tools
                    .definitions()
                    .into_iter()
                    .map(|t| json!({"name": t.name, "description": t.description, "inputSchema": t.input_schema}))
                    .collect();
                result(id, json!({"tools": list}))
            }
            "tools/call" => {
                let Some(name) = params.get("name").and_then(Value::as_str) else {
                    return Some(error(id, -32602, "Tool name missing"));
                };
                let arguments = params.get("arguments").cloned().unwrap_or(Value::Null);
                match self.tools.call(name, &arguments) {
                    Ok(text) => result(id, json!({"content": [{"type": "text", "text": text}]})),
                    Err(e) => result(
                        id,
                        json!({"content": [{"type": "text", "text": e.to_string()}], "isError": true}),
                    ),
                }
            }
            other => error(id, -32601, &format!("Unknown method: {other}")),
        })
    }

    /// Käsittelee yhden stdin-rivin. Tyhjä rivi ja ilmoitukset → `None`.
    pub fn handle_line(&self, line: &str) -> Option<String> {
        let trimmed = line.trim();
        if trimmed.is_empty() {
            return None;
        }
        match serde_json::from_str::<Value>(trimmed) {
            Ok(message) => self.handle(&message).map(|v| serialize(&v)),
            Err(_) => Some(serialize(&error(Value::Null, -32700, "JSON parse error"))),
        }
    }
}

fn result(id: Value, result: Value) -> Value {
    json!({"jsonrpc": "2.0", "id": id, "result": result})
}

fn error(id: Value, code: i64, message: &str) -> Value {
    json!({"jsonrpc": "2.0", "id": id, "error": {"code": code, "message": message}})
}
