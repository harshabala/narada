import { afterEach, beforeEach, describe, expect, test } from "bun:test";
import * as fs from "node:fs";
import * as path from "node:path";
import { Client } from "@modelcontextprotocol/sdk/client/index.js";
import { InMemoryTransport } from "@modelcontextprotocol/sdk/inMemory.js";
import { ROOT, makeSandbox, mcpCall, readToken, startBridge } from "./harden-testutil.ts";
import { auditLogPath, recordAudit } from "./audit.ts";
import { createMcpServer, handleMcpRequest } from "./mcp-http.ts";
import { closeStore, openStore } from "./store.ts";

const saved: Record<string, string | undefined> = {};
let home = "";
beforeEach(() => {
  for (const k of ["NARADA_HOME", "NARADA_AUDIT_MAX_BYTES", "NARADA_DB_PATH"]) saved[k] = process.env[k];
  delete process.env.NARADA_DB_PATH;
  home = makeSandbox().home;
  process.env.NARADA_HOME = home;
  closeStore();
});
afterEach(() => {
  closeStore();
  for (const [k, v] of Object.entries(saved)) {
    if (v === undefined) delete process.env[k];
    else process.env[k] = v;
  }
});

const TOKEN = "f3a9c1d27b8e4406a5d1e9b07c2f4a68d3e5b1c97a04f6e2b8d0c3a1e7f95b42";
const FREE = "quarterly-plan-free-text-do-not-log";

async function stdioClient(): Promise<Client> {
  const [a, b] = InMemoryTransport.createLinkedPair();
  await createMcpServer("stdio").connect(a);
  const client = new Client({ name: "t", version: "1" });
  await client.connect(b);
  return client;
}

function everythingOnDisk(): string {
  const parts: string[] = [];
  for (const f of fs.readdirSync(home)) {
    if (f.startsWith("audit.log")) parts.push(fs.readFileSync(path.join(home, f), "utf-8"));
  }
  parts.push(JSON.stringify(openStore().db.query("SELECT * FROM audit").all()));
  return parts.join("\n");
}

describe("audit metadata", () => {
  test("records stdio and http tool calls in the table and the JSONL mirror", async () => {
    const client = await stdioClient();
    const r = await client.callTool({ name: "narada_create_task", arguments: { project: "aud-proj", agent: "Claude Code", title: FREE } });
    expect(r.isError).toBeFalsy();
    await client.callTool({ name: "narada_claim", arguments: { project: "aud-proj", agent: "Claude Code", task_id: "nope" } });

    const res = await handleMcpRequest(
      new Request("http://127.0.0.1:1/mcp", {
        method: "POST",
        headers: { "Content-Type": "application/json", Accept: "application/json, text/event-stream" },
        body: JSON.stringify({ jsonrpc: "2.0", id: 1, method: "tools/call", params: { name: "narada_list_tasks", arguments: { project: "aud-proj", agent: "Cursor" } } }),
      }),
    );
    expect(res.status).toBe(200);

    const rows = openStore().listAudit({});
    expect(rows.map((x) => [x.transport, x.tool, x.ok])).toEqual([
      ["stdio", "narada_create_task", true],
      ["stdio", "narada_claim", false],
      ["http", "narada_list_tasks", true],
    ]);
    expect(rows[0]!.project).toBe("aud-proj");
    expect(rows[0]!.actor).toBe("Claude Code");
    expect(rows[0]!.bytesIn).toBeGreaterThan(0);
    expect(rows[0]!.bytesOut).toBeGreaterThan(0);
    expect(rows[1]!.errorCode).toBe("tool_error");
    const lines = fs.readFileSync(auditLogPath(), "utf-8").trim().split("\n").map((l) => JSON.parse(l));
    expect(lines.length).toBe(3);
    expect(lines[2]).toMatchObject({ transport: "http", tool: "narada_list_tasks", ok: true, actor: "Cursor" });
    expect(Object.keys(lines[0]).sort()).toEqual(["actor", "bytes_in", "bytes_out", "duration_ms", "error_code", "id", "ok", "project", "tool", "transport", "ts"]);
    expect(fs.statSync(auditLogPath()).mode & 0o777).toBe(0o600);
    expect(everythingOnDisk()).not.toContain(FREE);
  });

  test("fuzz: token-like strings and free text in any argument never reach the audit log", async () => {
    const client = await stdioClient();
    const evil = [TOKEN, TOKEN.toUpperCase(), `Bearer ${TOKEN}`, `${TOKEN.slice(0, 20)}-${TOKEN.slice(20)}`];
    for (const e of evil) {
      await client.callTool({ name: "narada_post_event", arguments: { project: e, agent: e, type: "progress", summary: `${FREE} ${e}`, payload: { k: e }, client_event_id: e.slice(0, 50) } });
      await client.callTool({ name: e.slice(0, 60), arguments: { project: e, agent: e, secret: e } });
      await client.callTool({ name: "narada_claim", arguments: { project: "ok-proj", agent: `${e} ${FREE}`, task_id: e } });
    }
    await client.callTool({ name: "narada_post_event", arguments: { project: "ok-proj", agent: `Bearer ${TOKEN}`, type: "progress", summary: FREE } });
    const disk = everythingOnDisk().toLowerCase();
    expect(openStore().listAudit({}).length).toBeGreaterThanOrEqual(13);
    for (const needle of [TOKEN, TOKEN.slice(0, 20), TOKEN.slice(20), FREE]) expect(disk).not.toContain(needle.toLowerCase());
    expect(disk).not.toContain("bearer");
    const unknown = openStore().listAudit({}).filter((r) => r.tool === "unknown");
    expect(unknown.length).toBe(4);
  });

  test("the table is append-only", () => {
    recordAudit({ transport: "rest", tool: "auth", ok: false, errorCode: "unauthorized" });
    const db = openStore().db;
    expect(() => db.exec("UPDATE audit SET ok = 1")).toThrow(/append-only/);
    expect(() => db.exec("DELETE FROM audit")).toThrow(/append-only/);
    expect(openStore().listAudit({}).length).toBe(1);
  });

  test("audit.log rotates at the size cap and keeps three files", () => {
    process.env.NARADA_AUDIT_MAX_BYTES = "1500";
    for (let i = 0; i < 120; i++) recordAudit({ transport: "http", tool: "narada_status", project: "p", actor: "PM", ok: true, durationMs: i });
    const files = fs.readdirSync(home).filter((f) => f.startsWith("audit.log")).sort();
    expect(files).toEqual(["audit.log", "audit.log.1", "audit.log.2"]);
    for (const f of files) {
      const st = fs.statSync(path.join(home, f));
      expect(st.size).toBeLessThanOrEqual(1500);
      expect(st.mode & 0o777).toBe(0o600);
    }
    expect(openStore().listAudit({ limit: 1000 }).length).toBe(120);
  });

  test("an audit failure never breaks the request", async () => {
    // mirror unwritable: audit.log is a directory
    fs.mkdirSync(auditLogPath());
    const client = await stdioClient();
    const a = await client.callTool({ name: "narada_create_task", arguments: { project: "aud-proj", agent: "PM", title: "still works" } });
    expect(a.isError).toBeFalsy();
    expect(() => recordAudit({ transport: "rest", tool: "x", ok: true })).not.toThrow();
    // db unwritable: table gone
    fs.rmdirSync(auditLogPath());
    openStore().db.exec("DROP TRIGGER audit_no_delete; DROP TABLE audit");
    const b = await client.callTool({ name: "narada_create_task", arguments: { project: "aud-proj", agent: "PM", title: "still works too" } });
    expect(b.isError).toBeFalsy();
    const res = await handleMcpRequest(
      new Request("http://127.0.0.1:1/mcp", {
        method: "POST",
        headers: { "Content-Type": "application/json", Accept: "application/json, text/event-stream" },
        body: JSON.stringify({ jsonrpc: "2.0", id: 1, method: "tools/call", params: { name: "narada_list_tasks", arguments: { project: "aud-proj", agent: "PM" } } }),
      }),
    );
    expect(res.status).toBe(200);
    expect(JSON.stringify(await res.json())).toContain("still works");
  });

  test("narada audit prints rows and honours --since and --limit", () => {
    const sb = makeSandbox();
    const run = (...a: string[]) => Bun.spawnSync(["bun", "cli.ts", "audit", ...a], { cwd: ROOT, env: sb.env });
    expect(run().stdout.toString()).toContain("No audit rows yet");
    process.env.NARADA_HOME = sb.home;
    for (let i = 0; i < 5; i++) recordAudit({ transport: "http", tool: "narada_status", project: "p", actor: "PM", ok: i !== 3, errorCode: i === 3 ? "tool_error" : null });
    closeStore();
    const all = run("--json").stdout.toString().trim().split("\n").map((l) => JSON.parse(l));
    expect(all.map((r) => r.id)).toEqual([1, 2, 3, 4, 5]);
    const since = run("--since", "3", "--json").stdout.toString().trim().split("\n").map((l) => JSON.parse(l));
    expect(since.map((r) => r.id)).toEqual([4, 5]);
    const last = run("--limit", "2", "--json").stdout.toString().trim().split("\n").map((l) => JSON.parse(l));
    expect(last.map((r) => r.id)).toEqual([4, 5]);
    expect(run().stdout.toString()).toContain("code=tool_error");
    expect(run("--limit", "0").exitCode).not.toBe(0);
  });
});

describe("bridge audit", () => {
  test("REST writes, MCP calls and failed auth are recorded without token material", async () => {
    const sb = makeSandbox();
    process.env.NARADA_HOME = sb.home;
    const bridge = await startBridge(sb, 4633);
    try {
      const tok = readToken(sb);
      const bogus = "deadbeef".repeat(8);
      expect((await fetch(`${bridge.base}/api/projects`, { headers: { Authorization: `Bearer ${bogus}` } })).status).toBe(401);
      expect((await fetch(`${bridge.base}/api/projects`)).status).toBe(401);
      expect((await fetch(`${bridge.base}/api/projects`, { headers: { Authorization: `Bearer ${tok}`, Origin: "https://evil.example" } })).status).toBe(403);
      const init = await fetch(`${bridge.base}/api/init`, {
        method: "POST",
        headers: { Authorization: `Bearer ${tok}`, "Content-Type": "application/json" },
        body: JSON.stringify({ projectName: "rest-proj", goal: FREE }),
      });
      expect(init.status).toBe(200);
      expect((await fetch(`${bridge.base}/api/init`, { method: "POST", headers: { Authorization: `Bearer ${tok}`, "Content-Type": "application/json" }, body: "{}" })).status).toBe(400);
      expect((await mcpCall(bridge.base, tok, "narada_status", { project: "rest-proj", agent: "Codex" })).status).toBe(200);
      await Bun.sleep(100);

      const store = (await import("./store.ts")).openStore();
      const rows = store.listAudit({ limit: 100 });
      const auth = rows.filter((r) => r.tool === "auth");
      expect(auth.map((r) => r.errorCode)).toEqual(["unauthorized", "unauthorized", "origin_not_allowed"]);
      expect(auth.every((r) => !r.ok)).toBe(true);
      const writes = rows.filter((r) => r.transport === "rest" && r.tool !== "auth");
      expect(writes.map((r) => [r.tool, r.ok, r.errorCode])).toEqual([
        ["POST /api/init", true, null],
        ["POST /api/init", false, "http_400"],
      ]);
      expect(writes[0]!.project).toBe("rest-proj");
      expect(rows.some((r) => r.transport === "http" && r.tool === "narada_status" && r.actor === "Codex")).toBe(true);
      expect(rows.some((r) => r.tool === "GET /api/projects")).toBe(false);

      const disk = fs.readFileSync(path.join(sb.home, "audit.log"), "utf-8") + JSON.stringify(rows);
      for (const secret of [tok, bogus, FREE, "evil.example"]) expect(disk).not.toContain(secret);
      store.close();
    } finally {
      await bridge.stop();
    }
  });
});
