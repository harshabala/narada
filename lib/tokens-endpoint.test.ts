import { expect, test } from "bun:test";
import { spawn } from "node:child_process";
import * as fs from "node:fs";
import * as os from "node:os";
import * as path from "node:path";

const ROOT = path.resolve(import.meta.dir, "..");
const PORT = 4623;
const nh = fs.mkdtempSync(path.join(os.tmpdir(), "narada-tok-home-"));
const fake = fs.mkdtempSync(path.join(os.tmpdir(), "narada-tok-agents-"));
const sid = "22222222-2222-2222-2222-222222222222";
const f = path.join(fake, ".claude/projects/-w-Demo", `${sid}.jsonl`);
fs.mkdirSync(path.dirname(f), { recursive: true });
const line = { type: "assistant", sessionId: sid, cwd: "/w/Demo", timestamp: "2026-01-01T00:00:00Z", message: { id: "m1", model: "m", content: [{ type: "tool_use", name: "Edit", input: { file_path: "/w/Demo/a.ts" } }], usage: { input_tokens: 1, cache_creation_input_tokens: 2, cache_read_input_tokens: 3, output_tokens: 4 } } };
fs.writeFileSync(f, JSON.stringify(line) + "\n");

test("GET /api/tokens serves the baseline (isolated home, own port)", async () => {
  process.env.NARADA_HOME = nh;
  const { getBridgeToken } = await import("./security.ts");
  const token = getBridgeToken();
  const env = { ...process.env, NARADA_HOME: nh, HOME: fake, PORT: String(PORT), NARADA_SKIP_VAULT_GIT: "1", OBSIDIAN_VAULT_PATH: path.join(nh, "vault") } as Record<string, string>;
  delete env.NARADA_DB_PATH;
  const p = spawn("bun", ["run", "http-server.ts"], { cwd: ROOT, env, stdio: "ignore" });
  try {
    for (let i = 0; i < 100; i++) {
      try {
        if ((await fetch(`http://127.0.0.1:${PORT}/health`)).ok) break;
      } catch {}
      await Bun.sleep(100);
    }
    let body: any = { ready: false };
    for (let i = 0; i < 100 && !body.ready; i++) {
      const res = await fetch(`http://127.0.0.1:${PORT}/api/tokens`, { headers: { Authorization: `Bearer ${token}` } });
      expect(res.status).toBe(200);
      body = await res.json();
      if (!body.ready) await Bun.sleep(100); // first call starts the background scan
    }
    expect(body.ready).toBe(true);
    expect(body.rows[0]).toMatchObject({ agent: "claude-code", project: "demo", coldWithEdit: 1, medianTotalBeforeEdit: 10 });
    const ov = await fetch(`http://127.0.0.1:${PORT}/api/owner-view?project=Demo`, { headers: { Authorization: `Bearer ${token}` } });
    expect(ov.status).toBe(200);
    const view = (await ov.json()) as any;
    expect(view.tokens.rows[0]).toMatchObject({ agent: "Claude Code", fresh: 7, total: 10 });
    expect(view.assignments).toEqual([]);
    expect((await fetch(`http://127.0.0.1:${PORT}/api/owner-view?project=..%2Fx`, { headers: { Authorization: `Bearer ${token}` } })).status).toBe(400);
  } finally {
    p.kill();
  }
});
