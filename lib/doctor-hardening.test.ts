import { afterEach, beforeEach, describe, expect, test } from "bun:test";
import * as fs from "node:fs";
import * as path from "node:path";
import { makeSandbox } from "./harden-testutil.ts";
import { recordAudit } from "./audit.ts";
import { rotateToken } from "./rotate.ts";
import { getBridgeToken, prevTokenPath } from "./security.ts";
import { closeStore, openStore } from "./store.ts";
import { adoptProject, runDoctor } from "./vault.ts";

const KEYS = ["NARADA_HOME", "OBSIDIAN_VAULT_PATH", "NARADA_DB_PATH", "NARADA_RATE_READ", "NARADA_AUDIT_MAX_BYTES", "NARADA_SKIP_VAULT_GIT"];
const saved: Record<string, string | undefined> = {};
let sb: ReturnType<typeof makeSandbox>;
beforeEach(() => {
  for (const k of KEYS) saved[k] = process.env[k];
  delete process.env.NARADA_DB_PATH;
  sb = makeSandbox();
  process.env.NARADA_HOME = sb.home;
  process.env.OBSIDIAN_VAULT_PATH = sb.vault;
  process.env.NARADA_SKIP_VAULT_GIT = "1";
  closeStore();
});
afterEach(() => {
  closeStore();
  for (const k of KEYS) {
    if (saved[k] === undefined) delete process.env[k];
    else process.env[k] = saved[k];
  }
});

const doctor = async () => {
  const r = await runDoctor({ port: 4636, vaultPath: sb.vault });
  return Object.fromEntries(r.checks.map((c) => [c.name, c]));
};

describe("doctor hardening checks", () => {
  test("healthy defaults", async () => {
    openStore();
    const c = await doctor();
    expect(c["schema-version"]!.ok).toBe(true);
    expect(c["store-wal"]!.detail).toContain("wal");
    expect(c["store-perms"]!.ok).toBe(true);
    expect(c["audit-log"]!.ok).toBe(true);
    expect(c["token-prev"]!.ok).toBe(true);
    expect(c["projection-mode"]!.detail).toContain("markdown");
    expect(c["rate-limit"]!.detail).toContain("600 reads / 120 writes");
  });

  test("loose db permissions fail with a fix", async () => {
    const store = openStore();
    store.setMeta("x", "y");
    fs.chmodSync(store.file, 0o644);
    const c = await doctor();
    expect(c["store-perms"]!.ok).toBe(false);
    expect(c["store-perms"]!.detail).toContain("chmod 600");
  });

  test("wrong schema_version fails", async () => {
    openStore().setMeta("schema_version", "1");
    const c = await doctor();
    expect(c["schema-version"]!.ok).toBe(false);
    expect(c["schema-version"]!.detail).toMatch(/expects/);
  });

  test("audit log permissions and oversize are reported", async () => {
    recordAudit({ transport: "http", tool: "narada_status", ok: true });
    const log = path.join(sb.home, "audit.log");
    expect((await doctor())["audit-log"]!.ok).toBe(true);
    fs.chmodSync(log, 0o644);
    expect((await doctor())["audit-log"]!.detail).toContain("chmod 600");
    fs.chmodSync(log, 0o600);
    process.env.NARADA_AUDIT_MAX_BYTES = "10";
    const c = await doctor();
    expect(c["audit-log"]!.ok).toBe(false);
    expect(c["audit-log"]!.detail).toContain("rotation cap");
  });

  test("token.prev: active grace, stale warning, malformed failure", async () => {
    getBridgeToken();
    rotateToken();
    expect((await doctor())["token-prev"]!.detail).toContain("grace active");
    const prev = JSON.parse(fs.readFileSync(prevTokenPath(), "utf-8"));
    fs.writeFileSync(prevTokenPath(), JSON.stringify({ ...prev, expires_at: Date.now() - 1000 }), { mode: 0o600 });
    const stale = (await doctor())["token-prev"]!;
    expect(stale.detail).toMatch(/warning: stale grace file/);
    expect(stale.detail).toContain("rm ");
    fs.writeFileSync(prevTokenPath(), "garbage", { mode: 0o600 });
    expect((await doctor())["token-prev"]!.ok).toBe(false);
  });

  test("invalid rate-limit env fails; projection mode is reported", async () => {
    process.env.NARADA_RATE_READ = "lots";
    const c = await doctor();
    expect(c["rate-limit"]!.ok).toBe(false);
    expect(c["rate-limit"]!.detail).toContain("NARADA_RATE_READ");
  });

  test("git hooks: intact adopted project passes; interpolated project name or missing end marker fails", async () => {
    const repo = fs.mkdtempSync(path.join(sb.home, "repo-"));
    Bun.spawnSync(["git", "init", "-q", repo]);
    adoptProject({ repoPath: repo, projectName: "hooky", vaultPath: sb.vault });
    openStore().registerProject("hooky", repo);
    expect((await doctor())["git-hooks"]!.ok).toBe(true);

    const hook = path.join(repo, ".git", "hooks", "post-commit");
    const original = fs.readFileSync(hook, "utf-8");
    fs.writeFileSync(hook, original.replace('progress "$P"', 'progress "hooky"'));
    let c = (await doctor())["git-hooks"]!;
    expect(c.ok).toBe(false);
    expect(c.detail).toContain("interpolated");

    fs.writeFileSync(hook, original.replace("# <<< narada adopt <<<", ""));
    c = (await doctor())["git-hooks"]!;
    expect(c.ok).toBe(false);
    expect(c.detail).toContain("end marker");
  });
});
