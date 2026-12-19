//! Pajan MCP-palvelin: JSON-RPC stdio-yhteydellä, yksi JSON-viesti per rivi.

pub mod json;
pub mod server;
pub mod tools;

pub use server::McpServer;
pub use tools::ToolRegistry;
