import { afterAll, beforeAll, describe, expect, test } from "bun:test";
import { spawn, type ChildProcess } from "node:child_process";
import * as fs from "node:fs";
import * as os from "node:os";
import * as path from "node:path";
import { Client } from "@modelcontextprotocol/sdk/client/index.js";
import { StdioClientTransport } from "@modelcontextprotocol/sdk/client/stdio.js";
import { StreamableHTTPClientTransport } from "@modelcontextprotocol/sdk/client/streamableHttp.js";

const ROOT = path.resolve(import.meta.dir, "..");
const PORT = 4611;
const BASE = `http://127.0.0.1:${PORT}`;
const home = fs.mkdtempSync(path.join(os.tmpdir(), "narada-int-home-"));
const vault = fs.mkdtempSync(path.join(os.tmpdir(), "narada-int-vault-"));
const env = { ...process.env, NARADA_HOME: home, OBSIDIAN_VAULT_PATH: vault, NARADA_SKIP_VAULT_GIT: "1", PORT: String(PORT) } as Record<string, string>;
delete env.NARADA_DB_PATH;
process.env.NARADA_HOME = home;
process.env.OBSIDIAN_VAULT_PATH = vault;

const { getBridgeToken } = await import("./security.ts");
const { initProject } = await import("./vault.ts");
const token = getBridgeToken();
const auth = { Authorization: `Bearer ${token}` };

let bridge: ChildProcess;
beforeAll(async () => {
  initProject({ projectName: "loop-http", goal: "g", vaultPath: vault });
  initProject({ projectName: "loop-stdio", goal: "g", vaultPath: vault });
  bridge = spawn("bun", ["run", "http-server.ts"], { cwd: ROOT, env, stdio: "ignore" });
  for (let i = 0; i < 100; i++) {
    try {
      if ((await fetch(`${BASE}/health`)).ok) return;
    } catch {}
    await Bun.sleep(50);
  }
  throw new Error("bridge did not start");
});
afterAll(() => {
  bridge?.kill();
});

async function fullLoop(client: Client, project: string) {
  const { tools } = await client.listTools();
  const names = tools.map((t) => t.name);
  expect(names.slice(0, 7)).toEqual(["narada_status", "narada_route", "narada_recipe_list", "narada_why", "narada_get_context", "narada_get_reference", "narada_get_handoff"]);
  expect(tools.find((t) => t.name === "narada_claim")!.outputSchema).toBeDefined();

  const call = async (name: string, args: Record<string, unknown>) => {
    const r = await client.callTool({ name, arguments: { project, agent: "Claude Code", ...args } });
    if (r.isError) throw new Error(`${name}: ${JSON.stringify(r.content)}`);
    return r.structuredContent as any;
  };

  const before = (await call("narada_get_events", {})).last_id;
  expect((await call("narada_get_handoff", {})).handoff).toContain("Active Agent Handoff");
  const { task_id } = await call("narada_create_task", { title: "do the thing" });
  const claim = await call("narada_claim", { task_id });
  await call("narada_post_event", { type: "progress", summary: "working", claim_id: claim.claim_id });
  await call("narada_post_event", { type: "blocked", summary: "need input" });
  expect((await call("narada_status", {})).attention).toContainEqual({ project, reasons: ["blocked"] });
  await call("narada_open_issue", { severity: "warn", title: "found a bug" });
  await call("narada_write_handoff", { to_agent: "Codex", summary: "did it", next_steps: "review" });
  await call("narada_unclaim", { claim_id: claim.claim_id, done: true });

  const stale = await client.callTool({ name: "narada_heartbeat", arguments: { project, agent: "Claude Code", claim_id: claim.claim_id } });
  expect(stale.isError).toBe(true);
  expect(JSON.stringify(stale.content)).toContain("call narada_claim again");

  const events = (await call("narada_get_events", { since_id: before })).events;
  expect(events.map((e: any) => e.type)).toEqual(["claimed", "progress", "blocked", "issue", "handoff", "done"]);
  expect(events.every((e: any) => e.actor === "Claude Code")).toBe(true);
}

describe("stdio MCP", () => {
  test("full loop with the SDK client", async () => {
    const client = new Client({ name: "it", version: "0" });
    await client.connect(new StdioClientTransport({ command: "bun", args: ["run", "server.ts"], cwd: ROOT, env }));
    try {
      await fullLoop(client, "loop-stdio");
      const { tools } = await client.listTools();
      expect(tools.map((t) => t.name)).toContain("adopt_project");
    } finally {
      await client.close();
    }
  }, 30_000);
});

describe("HTTP MCP", () => {
  test("full loop with the SDK client and bearer token", async () => {
    const client = new Client({ name: "it", version: "0" });
    await client.connect(new StreamableHTTPClientTransport(new URL(`${BASE}/mcp`), { requestInit: { headers: auth } }));
    try {
      await fullLoop(client, "loop-http");
      const { tools } = await client.listTools();
      expect(tools.map((t) => t.name)).not.toContain("adopt_project");
      expect(tools.map((t) => t.name)).toContain("list_projects");
    } finally {
      await client.close();
    }
  }, 30_000);

  const init = JSON.stringify({ jsonrpc: "2.0", id: 1, method: "initialize", params: { protocolVersion: "2025-06-18", capabilities: {}, clientInfo: { name: "raw", version: "0" } } });
  const post = (headers: Record<string, string>) =>
    fetch(`${BASE}/mcp`, { method: "POST", body: init, headers: { "Content-Type": "application/json", Accept: "application/json, text/event-stream", ...headers } });

  test("401 without a token, 401 with a wrong token", async () => {
    expect((await post({})).status).toBe(401);
    expect((await post({ Authorization: "Bearer nope" })).status).toBe(401);
  });

  test("403 on a foreign Origin even with the token", async () => {
    expect((await post({ ...auth, Origin: "https://evil.example" })).status).toBe(403);
  });

  test("415 for non-JSON POST", async () => {
    const r = await fetch(`${BASE}/mcp`, { method: "POST", body: "x", headers: { ...auth, "Content-Type": "text/plain" } });
    expect(r.status).toBe(415);
  });

  test("GET and DELETE are 405", async () => {
    for (const method of ["GET", "DELETE"]) {
      expect((await fetch(`${BASE}/mcp`, { method, headers: auth })).status).toBe(405);
    }
  });

  test("raw initialize returns JSON without a session id", async () => {
    const r = await post(auth);
    expect(r.status).toBe(200);
    expect(r.headers.get("content-type")).toContain("application/json");
    expect(r.headers.get("mcp-session-id")).toBeNull();
    expect(((await r.json()) as any).result.serverInfo.name).toBe("narada");
  });
});

describe("REST and SSE feed", () => {
  test("GET /api/attention and /api/store-events shapes", async () => {
    const att: any = await (await fetch(`${BASE}/api/attention`, { headers: auth })).json();
    expect(att.attention).toContainEqual({ project: "loop-http", reasons: ["1 open warn issue"] });
    const ev: any = await (await fetch(`${BASE}/api/store-events?project=loop-http&limit=3`, { headers: auth })).json();
    expect(ev.events).toHaveLength(3);
    expect(Object.keys(ev.events[0]).sort()).toEqual(["actor", "id", "payload", "project", "summary", "ts", "type"]);
    const since: any = await (await fetch(`${BASE}/api/store-events?since=${ev.events[2].id}&project=loop-http`, { headers: auth })).json();
    expect(since.events[0].id).toBeGreaterThan(ev.events[2].id);
    expect((await fetch(`${BASE}/api/store-events`)).status).toBe(401);
  });

  test("an event appended by another process reaches SSE within 1000 ms", async () => {
    const res = await fetch(`${BASE}/api/events`, { headers: auth });
    const reader = res.body!.getReader();
    const dec = new TextDecoder();
    let buf = "";
    const seen: { event: string; data: any; at: number }[] = [];
    const pump = (async () => {
      for (;;) {
        const { value, done } = await reader.read();
        if (done) return;
        buf += dec.decode(value, { stream: true });
        let i: number;
        while ((i = buf.indexOf("\n\n")) >= 0) {
          const block = buf.slice(0, i);
          buf = buf.slice(i + 2);
          const event = /^event: (.*)$/m.exec(block)?.[1];
          const data = /^data: (.*)$/m.exec(block)?.[1];
          if (event && data) seen.push({ event, data: JSON.parse(data), at: Date.now() });
        }
      }
    })();
    const waitFor = async (pred: (s: (typeof seen)[number]) => boolean, ms: number) => {
      const end = Date.now() + ms;
      while (Date.now() < end) {
        const hit = seen.find(pred);
        if (hit) return hit;
        await Bun.sleep(10);
      }
      return undefined;
    };
    expect(await waitFor((s) => s.event === "connected", 2000)).toBeDefined();

    const script = `import { openStore } from "./lib/store.ts"; openStore().appendEvent({ project: "loop-http", actor: "CLI", type: "needs_review", summary: "from another process", clientEventId: "sse-${Date.now()}" }); console.log(Date.now());`;
    const child = spawn("bun", ["-e", script], { cwd: ROOT, env });
    let out = "";
    child.stdout.on("data", (d) => (out += d));
    await new Promise((r) => child.on("close", r));
    const wroteAt = Number(out.trim());
    expect(wroteAt).toBeGreaterThan(0);

    const storeEvent = await waitFor((s) => s.event === "store_event" && s.data.summary === "from another process", 3000);
    expect(storeEvent).toBeDefined();
    expect(Object.keys(storeEvent!.data).sort()).toEqual(["actor", "id", "project", "summary", "ts", "type"]);
    const latency = storeEvent!.at - wroteAt;
    console.log(`SSE store_event latency from another process: ${latency} ms`);
    expect(latency).toBeLessThanOrEqual(1000);

    const attention = await waitFor((s) => s.event === "attention" && JSON.stringify(s.data).includes("needs_review"), 3000);
    expect(attention).toBeDefined();
    expect(attention!.data.attention.find((a: any) => a.project === "loop-http").reasons).toContain("needs_review");

    await reader.cancel();
    await pump.catch(() => {});
  }, 20_000);
});
