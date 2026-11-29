import { expect, test } from "bun:test";
import { spawn, spawnSync } from "node:child_process";
import * as fs from "node:fs";
import * as os from "node:os";
import * as path from "node:path";

const ROOT = path.resolve(import.meta.dir, "..");
const PORT = 4637;
const home = fs.mkdtempSync(path.join(os.tmpdir(), "narada-statusline-auth-"));
const sample = JSON.stringify({
  model: { display_name: "Opus" },
  rate_limits: {
    five_hour: { used_percentage: 37, resets_at: 4_000_000_000 },
    seven_day: { used_percentage: 10, resets_at: 4_000_000_000 },
  },
});

test("the real relay rejects a status line without the bridge token and records it with the token", async () => {
  process.env.NARADA_HOME = home;
  const { getBridgeToken } = await import("./security.ts");
  const token = getBridgeToken({ ...process.env, NARADA_HOME: home });
  const env = {
    ...process.env,
    NARADA_HOME: home,
    PORT: String(PORT),
    NARADA_SKIP_VAULT_GIT: "1",
    OBSIDIAN_VAULT_PATH: path.join(home, "vault"),
  } as Record<string, string>;
  delete env.NARADA_DB_PATH;
  const server = spawn("bun", ["run", "http-server.ts"], { cwd: ROOT, env, stdio: "ignore" });
  try {
    for (let i = 0; i < 50; i++) {
      try {
        if ((await fetch(`http://127.0.0.1:${PORT}/health`)).ok) break;
      } catch {}
      await Bun.sleep(100);
    }
    const denied = await fetch(`http://127.0.0.1:${PORT}/api/capacity/claude`, {
      method: "POST",
      headers: { "content-type": "application/json" },
      body: sample,
    });
    expect(denied.status).toBe(401);

    const script = path.join(ROOT, "scripts/narada-statusline.ts");
    const posted = spawnSync("bun", ["run", script], {
      input: sample,
      encoding: "utf8",
      timeout: 2000,
      env: { ...env, PORT: String(PORT) },
    });
    expect(posted.status).toBe(0);
    expect(posted.stdout).toContain("Opus · 5h 37% · 7d 10%");

    const saved = await fetch(`http://127.0.0.1:${PORT}/api/capacity`, {
      headers: { Authorization: `Bearer ${token}` },
    });
    expect(saved.status).toBe(200);
    const body = await saved.json() as { rows: Array<{ agent: string; window: string; usedPct: number | null; source: string }> };
    expect(body.rows).toContainEqual(expect.objectContaining({ agent: "claude-code", window: "5h", usedPct: 37, source: "live" }));
  } finally {
    server.kill();
  }
}, 20_000);
