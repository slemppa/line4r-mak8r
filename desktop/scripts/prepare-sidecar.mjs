// Kääntää paja-mcp:n ja kopioi sen Tauri-sidecariksi: src-tauri/binaries/paja-mcp-<target-triple>[.exe].
// Ajetaan automaattisesti ennen `tauri dev`- ja `tauri build` -komentoja.
import { execFileSync } from "node:child_process";
import { copyFileSync, mkdirSync } from "node:fs";
import { dirname, join } from "node:path";
import { fileURLToPath } from "node:url";

const root = join(dirname(fileURLToPath(import.meta.url)), "..", "..");
const release = process.argv.includes("--release");
const target =
  process.env.TAURI_ENV_TARGET_TRIPLE ||
  process.env.PAJA_TARGET ||
  execFileSync("rustc", ["--print", "host-tuple"], { encoding: "utf8" }).trim();
const ext = target.includes("windows") ? ".exe" : "";

const args = ["build", "-p", "paja-mcp", "--target", target];
if (release) args.push("--release");
execFileSync("cargo", args, { cwd: root, stdio: "inherit" });

const from = join(root, "target", target, release ? "release" : "debug", `paja-mcp${ext}`);
const to = join(root, "desktop", "src-tauri", "binaries", `paja-mcp-${target}${ext}`);
mkdirSync(dirname(to), { recursive: true });
copyFileSync(from, to);
console.log(`sidecar: ${to}`);
