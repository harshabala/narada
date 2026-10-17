import { Database } from "bun:sqlite";
import { afterEach, beforeEach, expect, test } from "bun:test";
import { spawnSync } from "node:child_process";
import * as fs from "node:fs";
import * as os from "node:os";
import * as path from "node:path";
import { createBackup, restoreBackup } from "./backup.ts";
import { closeStore, openStore } from "./store.ts";
import { initProject, logProgress } from "./vault.ts";

const KEYS = ["NARADA_HOME", "NARADA_EXPORT_DIR", "NARADA_DB_PATH", "NARADA_SKIP_VAULT_GIT", "OBSIDIAN_VAULT_PATH"];
let saved: Record<string, string | undefined>;
let root: string;
let home: string;
let exportDir: string;
const notRunning = async () => false;

function useMachine(name: string) {
  closeStore();
  home = path.join(root, name, "home");
  exportDir = path.join(root, name, "export");
  fs.mkdirSync(home, { recursive: true });
  fs.mkdirSync(exportDir, { recursive: true });
  process.env.NARADA_HOME = home;
  process.env.NARADA_EXPORT_DIR = exportDir;
}

function seed() {
  initProject({ projectName: "Alpha", goal: "Ship alpha", vaultPath: exportDir });
  logProgress({ projectName: "Alpha", agentName: "codex", status: "in_progress", milestoneOrTask: "wire it", vaultPath: exportDir });
  openStore().createTask("Alpha", "a task");
  fs.writeFileSync(path.join(home, "token"), "x".repeat(64), { mode: 0o600 });
  fs.writeFileSync(path.join(home, "config.toml"), `export_dir = "${exportDir}"\n`);
}

const eventCount = () => (openStore().db.query("SELECT COUNT(*) AS n FROM events").get() as { n: number }).n;

beforeEach(() => {
  saved = Object.fromEntries(KEYS.map((k) => [k, process.env[k]]));
  delete process.env.NARADA_DB_PATH;
  delete process.env.OBSIDIAN_VAULT_PATH;
  process.env.NARADA_SKIP_VAULT_GIT = "1";
  root = fs.mkdtempSync(path.join(os.tmpdir(), "narada-backup-test-"));
  useMachine("a");
});
afterEach(() => {
  closeStore();
  for (const k of KEYS) (saved[k] === undefined ? delete process.env[k] : (process.env[k] = saved[k]));
  fs.rmSync(root, { recursive: true, force: true });
});

test("backup -> restore on a fresh machine round-trips the store and export files, never tokens", async () => {
  seed();
  const before = eventCount();
  const out = path.join(root, "b.tar.gz");
  const { manifest } = createBackup({ out });
  expect(fs.statSync(out).mode & 0o777).toBe(0o600);
  expect(manifest.counts.events).toBe(before);
  expect(manifest.counts.tasks).toBe(1);
  const listing = spawnSync("tar", ["-tzf", out], { encoding: "utf-8" }).stdout;
  expect(listing).not.toMatch(/(^|\/)token/m);
  expect(listing).toContain("00-PRD.md");

  useMachine("b");
  const r = await restoreBackup({ file: out, yes: true, isBridgeRunning: notRunning });
  expect(r.applied).toBe(true);
  expect(eventCount()).toBe(before);
  expect(openStore().listTasks("Alpha")).toHaveLength(1);
  expect(fs.readFileSync(path.join(exportDir, "My Projects", "Alpha", "00-PRD.md"), "utf-8")).toContain("Ship alpha");
  expect(fs.existsSync(path.join(home, "token"))).toBe(false);
  expect(r.rebuilt).toBeGreaterThan(0);
});

test("dry run changes nothing; --yes moves current files aside and keeps this machine's config", async () => {
  seed();
  const out = path.join(root, "b.tar.gz");
  createBackup({ out });
  openStore().appendEvent({ project: "Alpha", actor: "x", type: "progress", summary: "after backup" });
  const after = eventCount();
  const prd = path.join(exportDir, "My Projects", "Alpha", "00-PRD.md");
  fs.writeFileSync(prd, "edited after backup");

  const dry = await restoreBackup({ file: out, isBridgeRunning: notRunning });
  expect(dry.applied).toBe(false);
  expect(dry.current?.events).toBe(after);
  expect(eventCount()).toBe(after);

  const r = await restoreBackup({ file: out, yes: true, isBridgeRunning: notRunning });
  expect(eventCount()).toBe(after - 1);
  const aside = new Database(path.join(r.preRestoreDir!, "narada.db"), { readonly: true });
  expect((aside.query("SELECT COUNT(*) AS n FROM events").get() as { n: number }).n).toBe(after);
  aside.close();
  expect(fs.readFileSync(prd, "utf-8")).toBe("edited after backup");
  expect(r.exportSkipped).toBeGreaterThan(0);
  expect(r.configKept).toBe(true);
  const dashboard = path.join(exportDir, "My Projects", "Alpha", "01-Dashboard.md");
  expect(fs.readFileSync(dashboard, "utf-8")).not.toContain("after backup");
  expect(fs.readdirSync(path.dirname(dashboard)).some((f) => f.includes(".bak-"))).toBe(false);
  expect(fs.existsSync(path.join(home, "config.toml.from-backup"))).toBe(true);
});

test("refuses while a bridge is running, and leaves everything in place", async () => {
  seed();
  const out = path.join(root, "b.tar.gz");
  createBackup({ out });
  const before = eventCount();
  await expect(restoreBackup({ file: out, yes: true, isBridgeRunning: async () => true })).rejects.toThrow(/bridge is running/);
  expect(eventCount()).toBe(before);
  expect(fs.readdirSync(home).some((f) => f.startsWith("pre-restore-"))).toBe(false);
});

test("rejects archives that are not backups, contain symlinks, or come from a newer schema", async () => {
  seed();
  const bad = path.join(root, "bad");
  fs.mkdirSync(bad);
  fs.writeFileSync(path.join(bad, "hello.txt"), "hi");
  spawnSync("tar", ["-czf", path.join(root, "notbackup.tar.gz"), "-C", bad, "."]);
  await expect(restoreBackup({ file: path.join(root, "notbackup.tar.gz") })).rejects.toThrow(/not a Narada backup/);

  const out = path.join(root, "b.tar.gz");
  createBackup({ out });
  const x = path.join(root, "x");
  fs.mkdirSync(x);
  spawnSync("tar", ["-xzf", out, "-C", x]);
  fs.symlinkSync("/etc/passwd", path.join(x, "evil"));
  spawnSync("tar", ["-czf", path.join(root, "symlink.tar.gz"), "-C", x, "."]);
  await expect(restoreBackup({ file: path.join(root, "symlink.tar.gz") })).rejects.toThrow(/symlink/);

  fs.rmSync(path.join(x, "evil"));
  const db = new Database(path.join(x, "narada.db"));
  db.run("UPDATE meta SET value = '999' WHERE key = 'schema_version'");
  db.close();
  spawnSync("tar", ["-czf", path.join(root, "newer.tar.gz"), "-C", x, "."]);
  await expect(restoreBackup({ file: path.join(root, "newer.tar.gz") })).rejects.toThrow(/newer than this Narada/);
});
