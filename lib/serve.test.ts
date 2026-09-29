import { describe, expect, test } from "bun:test";
import { spawn } from "node:child_process";
import { Client } from "@modelcontextprotocol/sdk/client/index.js";
import { StdioClientTransport } from "@modelcontextprotocol/sdk/client/stdio.js";
import * as path from "node:path";
import { ROOT, makeSandbox, readToken } from "./harden-testutil.ts";

const PORT = 4635;

function serve(sb: ReturnType<typeof makeSandbox>, port: number) {
  const proc = spawn("bun", ["cli.ts", "serve", "--port", String(port)], { cwd: ROOT, env: sb.env, stdio: ["ignore", "pipe", "pipe"] });
  let out = "";
  proc.stdout!.on("data", (d) => (out += d));
  proc.stderr!.on("data", (d) => (out += d));
  return { proc, output: () => out, exited: new Promise<number | null>((r) => proc.once("exit", (c) => r(c))) };
}

async function waitHealthy(base: string): Promise<void> {
  for (let i = 0; i < 200; i++) {
    try {
      if ((await fetch(`${base}/health`)).ok) return;
    } catch {}
    await Bun.sleep(50);
  }
  throw new Error("bridge did not start");
}

describe("narada serve", () => {
  test("starts in the foreground, answers, prints port/token path/audit path (not the token), and a second serve refuses", async () => {
    const sb = makeSandbox();
    const a = serve(sb, PORT);
    try {
      await waitHealthy(`http://127.0.0.1:${PORT}`);
      const tok = readToken(sb);
      const res = await fetch(`http://127.0.0.1:${PORT}/api/attention`, { headers: { Authorization: `Bearer ${tok}` } });
      expect(res.status).toBe(200);
      const out = a.output();
      expect(out).toContain(`127.0.0.1:${PORT}`);
      expect(out).toContain(path.join(sb.home, "token"));
      expect(out).toContain(path.join(sb.home, "audit.log"));
      expect(out).not.toContain(tok);

      const b = serve(sb, PORT);
      const code = await b.exited;
      expect(code).toBe(1);
      expect(b.output()).toMatch(/already in use/);
      expect(b.output()).toMatch(/Narada bridge/);
      // the first bridge is unharmed
      expect((await fetch(`http://127.0.0.1:${PORT}/health`)).status).toBe(200);
    } finally {
      a.proc.kill();
      await a.exited;
    }
  });

  test("refuses when a non-Narada process owns the port", async () => {
    const sb = makeSandbox();
    const blocker = Bun.serve({ port: PORT, hostname: "127.0.0.1", fetch: () => new Response("nope") });
    try {
      const s = serve(sb, PORT);
      expect(await s.exited).toBe(1);
      expect(s.output()).toMatch(/already in use \(another process/);
    } finally {
      blocker.stop(true);
    }
  });

  test("rejects a bad --port", async () => {
    const sb = makeSandbox();
    const r = Bun.spawnSync(["bun", "cli.ts", "serve", "--port", "99999"], { cwd: ROOT, env: sb.env });
    expect(r.exitCode).toBe(1);
    expect(r.stderr.toString()).toContain("--port");
  });
});

describe("narada mcp", () => {
  test("starts a stdio MCP server that answers tools/list and tools/call", async () => {
    const sb = makeSandbox();
    const client = new Client({ name: "t", version: "1" });
    await client.connect(new StdioClientTransport({ command: "bun", args: ["cli.ts", "mcp"], cwd: ROOT, env: sb.env }));
    try {
      const { tools } = await client.listTools();
      expect(tools.map((t) => t.name)).toContain("narada_status");
      const r = await client.callTool({ name: "narada_create_task", arguments: { project: "mcp-cli", agent: "PM", title: "hello" } });
      expect(r.isError).toBeFalsy();
    } finally {
      await client.close();
    }
  });
});
