// Build-time check for the packaged FamDash MCP (hosts/gaming/famdash-mcp-package.nix,
// installCheckPhase): start the installed wrapper the way Hermes does (stdio, env
// vars only), do initialize + tools/list, and fail unless the server answers with
// exactly the expected tool names. A runtime file missing from the install list makes
// the server die at import time, and this is where that shows up: at build time, not
// when Hermes first starts it.
//
// usage: node famdash-mcp-check.mjs <wrapper> <tool-name>...
import { spawn } from "node:child_process";
import { mkdtempSync, rmSync } from "node:fs";
import { tmpdir } from "node:os";
import { join } from "node:path";

const [wrapper, ...expected] = process.argv.slice(2);
if (!wrapper || expected.length === 0) {
  console.error("usage: famdash-mcp-check.mjs <wrapper> <tool-name>...");
  process.exit(2);
}

const dir = mkdtempSync(join(tmpdir(), "famdash-mcp-check-"));
const child = spawn(wrapper, [], {
  env: {
    PATH: process.env.PATH,
    // Dead loopback address: tools/list makes no request, so nothing is contacted.
    FAMDASH_BASE_URL: "http://127.0.0.1:9",
    FAMDASH_AUDIT_LOG: join(dir, "audit.jsonl"),
  },
  stdio: ["pipe", "pipe", "pipe"],
});

let stderr = "";
child.on("error", (e) => done(1, "famdash-mcp-check: cannot start " + wrapper + ": " + e.message));
child.stderr.on("data", (d) => (stderr += d));

const done = (code, msg) => {
  clearTimeout(timer);
  child.kill();
  rmSync(dir, { recursive: true, force: true });
  if (msg) console[code === 0 ? "log" : "error"](msg);
  if (code !== 0 && stderr) console.error("server stderr:\n" + stderr);
  process.exit(code);
};
const timer = setTimeout(() => done(1, "famdash-mcp-check: no tools/list answer within 30 s"), 30000);

child.on("exit", (code, sig) => done(1, `famdash-mcp-check: server exited early (code ${code}, signal ${sig})`));

let buf = "";
child.stdout.on("data", (d) => {
  buf += d;
  let i;
  while ((i = buf.indexOf("\n")) >= 0) {
    const line = buf.slice(0, i).trim();
    buf = buf.slice(i + 1);
    if (!line) continue;
    let msg;
    try {
      msg = JSON.parse(line);
    } catch {
      return done(1, "famdash-mcp-check: non-JSON line on stdout: " + line.slice(0, 200));
    }
    if (msg.id === 1) {
      if (msg.error || !msg.result) return done(1, "famdash-mcp-check: initialize failed: " + line.slice(0, 300));
      send({ jsonrpc: "2.0", method: "notifications/initialized" });
      send({ jsonrpc: "2.0", id: 2, method: "tools/list", params: {} });
    } else if (msg.id === 2) {
      if (msg.error || !msg.result) return done(1, "famdash-mcp-check: tools/list failed: " + line.slice(0, 300));
      const got = msg.result.tools.map((t) => t.name).sort();
      const want = [...expected].sort();
      if (JSON.stringify(got) !== JSON.stringify(want)) {
        return done(1, `famdash-mcp-check: tool names differ\n  expected: ${want.join(", ")}\n  got:      ${got.join(", ")}`);
      }
      return done(0, `famdash-mcp-check: ok, ${got.length} tools`);
    }
  }
});

function send(m) {
  child.stdin.write(JSON.stringify(m) + "\n");
}
send({
  jsonrpc: "2.0",
  id: 1,
  method: "initialize",
  params: { protocolVersion: "2025-06-18", capabilities: {}, clientInfo: { name: "famdash-mcp-check", version: "0" } },
});
