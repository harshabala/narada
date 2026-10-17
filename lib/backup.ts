import { Database } from "bun:sqlite";
import { spawnSync } from "node:child_process";
import * as fs from "node:fs";
import * as os from "node:os";
import * as path from "node:path";
import { configPath } from "./config.ts";
import { resolvePort, resolveVaultPath } from "./paths.ts";
import { knownProjects, projectProject } from "./projection.ts";
import { naradaHome } from "./security.ts";
import { SCHEMA_VERSION, closeStore, openStore, storePath } from "./store.ts";
import { PROJECTS_DIR_NAME } from "./vault.ts";

// A backup is a .tar.gz holding a consistent SQLite snapshot, config, audit logs and the export
// folder's project files (PRDs and attachments are not projections, so they must travel too).
// Auth tokens are never included: the bridge mints new ones on the restored machine.

const BACKUP_FORMAT = 1;
const AUDIT_FILES = ["audit.log", "audit.log.1", "audit.log.2"];

export interface BackupManifest {
  format: number;
  created: string;
  schema_version: number;
  counts: { events: number; tasks: number; issues: number; approvals: number; export_files: number };
}

function counts(db: Database): Omit<BackupManifest["counts"], "export_files"> {
  const n = (table: string) => (db.query(`SELECT COUNT(*) AS n FROM ${table}`).get() as { n: number }).n;
  return { events: n("events"), tasks: n("tasks"), issues: n("issues"), approvals: n("approvals") };
}

function schemaVersion(db: Database): number {
  const row = db.query("SELECT value FROM meta WHERE key = 'schema_version'").get() as { value: string } | null;
  return Number(row?.value ?? 0);
}

function tar(args: string[]): void {
  const r = spawnSync("tar", args, { encoding: "utf-8" });
  if (r.status !== 0) throw new Error(`tar ${args[0]} failed: ${(r.stderr || "").trim().slice(0, 300)}`);
}

function countFiles(dir: string): number {
  if (!fs.existsSync(dir)) return 0;
  let n = 0;
  for (const e of fs.readdirSync(dir, { withFileTypes: true, recursive: true })) if (e.isFile()) n++;
  return n;
}

/** Local time, e.g. 20261017-171658: file names should match the user's clock. */
function timestamp(d = new Date()): string {
  const p = (n: number) => String(n).padStart(2, "0");
  return `${d.getFullYear()}${p(d.getMonth() + 1)}${p(d.getDate())}-${p(d.getHours())}${p(d.getMinutes())}${p(d.getSeconds())}`;
}

function defaultBackupPath(): string {
  return path.join(os.homedir(), `narada-backup-${timestamp()}.tar.gz`);
}

export function createBackup(opts: { out?: string } = {}): { file: string; manifest: BackupManifest } {
  const out = path.resolve(opts.out ?? defaultBackupPath());
  if (fs.existsSync(out)) throw new Error(`${out} already exists; choose another --out`);
  const stage = fs.mkdtempSync(path.join(os.tmpdir(), "narada-backup-"));
  try {
    const store = openStore();
    // VACUUM INTO writes a consistent copy even while the daemon is writing.
    const snapshot = path.join(stage, "narada.db");
    store.db.run(`VACUUM INTO '${snapshot.replace(/'/g, "''")}'`);
    const db = new Database(snapshot, { readonly: true });
    const base = counts(db);
    const schema = schemaVersion(db);
    db.close();

    const home = naradaHome();
    const cfg = configPath();
    if (fs.existsSync(cfg)) fs.copyFileSync(cfg, path.join(stage, "config.toml"));
    for (const f of AUDIT_FILES) if (fs.existsSync(path.join(home, f))) fs.copyFileSync(path.join(home, f), path.join(stage, f));

    const projects = path.join(resolveVaultPath(), PROJECTS_DIR_NAME);
    const exported = path.join(stage, "export", PROJECTS_DIR_NAME);
    if (fs.existsSync(projects)) {
      fs.cpSync(projects, exported, { recursive: true, filter: (src) => path.basename(src) !== ".git" });
    }
    const manifest: BackupManifest = {
      format: BACKUP_FORMAT,
      created: new Date().toISOString(),
      schema_version: schema,
      counts: { ...base, export_files: countFiles(exported) },
    };
    fs.writeFileSync(path.join(stage, "manifest.json"), `${JSON.stringify(manifest, null, 2)}\n`);

    fs.mkdirSync(path.dirname(out), { recursive: true });
    tar(["-czf", out, "-C", stage, "."]);
    fs.chmodSync(out, 0o600);
    return { file: out, manifest };
  } finally {
    fs.rmSync(stage, { recursive: true, force: true });
  }
}

/** Extracts and validates a backup; the caller removes `dir`. */
function openBackup(file: string): { dir: string; manifest: BackupManifest } {
  if (!fs.existsSync(file)) throw new Error(`no such backup: ${file}`);
  const dir = fs.mkdtempSync(path.join(os.tmpdir(), "narada-restore-"));
  try {
    tar(["-xzf", file, "-C", dir]);
    const root = fs.realpathSync(dir);
    for (const e of fs.readdirSync(dir, { withFileTypes: true, recursive: true })) {
      const p = path.join(e.parentPath, e.name);
      if (e.isSymbolicLink()) throw new Error(`backup contains a symlink (${path.relative(dir, p)}); refusing to restore it`);
      if (!fs.realpathSync(p).startsWith(root)) throw new Error("backup contains a path outside its root; refusing to restore it");
    }
    let manifest: BackupManifest;
    try {
      manifest = JSON.parse(fs.readFileSync(path.join(dir, "manifest.json"), "utf-8"));
    } catch {
      throw new Error("not a Narada backup: manifest.json is missing or unreadable");
    }
    if (manifest.format !== BACKUP_FORMAT) throw new Error(`unsupported backup format ${manifest.format}`);
    const dbFile = path.join(dir, "narada.db");
    if (!fs.existsSync(dbFile)) throw new Error("not a Narada backup: narada.db is missing");
    const db = new Database(dbFile, { readonly: true });
    try {
      const check = (db.query("PRAGMA integrity_check").get() as { integrity_check: string }).integrity_check;
      if (check !== "ok") throw new Error(`backup database failed its integrity check: ${check}`);
      const schema = schemaVersion(db);
      if (schema > SCHEMA_VERSION) {
        throw new Error(`backup schema ${schema} is newer than this Narada (${SCHEMA_VERSION}); update Narada first`);
      }
    } finally {
      db.close();
    }
    return { dir, manifest };
  } catch (err) {
    fs.rmSync(dir, { recursive: true, force: true });
    throw err;
  }
}

async function bridgeIsRunning(port = resolvePort()): Promise<boolean> {
  try {
    const res = await fetch(`http://127.0.0.1:${port}/health`, { signal: AbortSignal.timeout(800) });
    return res.ok;
  } catch {
    return false;
  }
}

interface RestoreResult {
  applied: boolean;
  manifest: BackupManifest;
  current: Omit<BackupManifest["counts"], "export_files"> | null;
  preRestoreDir?: string;
  exportCopied?: number;
  exportSkipped?: number;
  configKept?: boolean;
  rebuilt?: number;
}

/** Dry run unless `yes`. Current files are moved aside, never deleted; existing export files are never overwritten. */
export async function restoreBackup(opts: {
  file: string;
  yes?: boolean;
  isBridgeRunning?: () => Promise<boolean>;
}): Promise<RestoreResult> {
  const { dir, manifest } = openBackup(path.resolve(opts.file));
  try {
    const dbPath = storePath();
    let current: RestoreResult["current"] = null;
    if (fs.existsSync(dbPath)) {
      const db = new Database(dbPath, { readonly: true });
      try {
        current = counts(db);
      } finally {
        db.close();
      }
    }
    if (!opts.yes) return { applied: false, manifest, current };

    if (await (opts.isBridgeRunning ?? (() => bridgeIsRunning()))()) {
      throw new Error(
        "a Narada bridge is running and would keep writing to the old database. Quit Narada.app and stop the daemon (`narada daemon uninstall`), then restore again.",
      );
    }

    closeStore();
    const home = naradaHome();
    fs.mkdirSync(home, { recursive: true, mode: 0o700 });
    const preRestoreDir = path.join(home, `pre-restore-${timestamp()}`);
    fs.mkdirSync(preRestoreDir, { mode: 0o700 });
    for (const f of [dbPath, `${dbPath}-wal`, `${dbPath}-shm`, ...AUDIT_FILES.map((a) => path.join(home, a))]) {
      if (fs.existsSync(f)) fs.renameSync(f, path.join(preRestoreDir, path.basename(f)));
    }
    fs.mkdirSync(path.dirname(dbPath), { recursive: true });
    fs.copyFileSync(path.join(dir, "narada.db"), dbPath);
    fs.chmodSync(dbPath, 0o600);
    for (const f of AUDIT_FILES) {
      const src = path.join(dir, f);
      if (fs.existsSync(src)) {
        fs.copyFileSync(src, path.join(home, f));
        fs.chmodSync(path.join(home, f), 0o600);
      }
    }

    // This machine's config (export folder, ports) wins; the backup's copy is kept beside it.
    const cfg = configPath();
    const backupCfg = path.join(dir, "config.toml");
    let configKept = false;
    if (fs.existsSync(backupCfg)) {
      if (fs.existsSync(cfg)) {
        fs.copyFileSync(backupCfg, `${cfg}.from-backup`);
        configKept = true;
      } else {
        fs.copyFileSync(backupCfg, cfg);
      }
    }

    let exportCopied = 0;
    let exportSkipped = 0;
    const from = path.join(dir, "export", PROJECTS_DIR_NAME);
    const to = path.join(resolveVaultPath(), PROJECTS_DIR_NAME);
    if (fs.existsSync(from)) {
      for (const e of fs.readdirSync(from, { withFileTypes: true, recursive: true })) {
        if (!e.isFile()) continue;
        const src = path.join(e.parentPath, e.name);
        const dest = path.join(to, path.relative(from, src));
        if (fs.existsSync(dest)) {
          exportSkipped++;
          continue;
        }
        fs.mkdirSync(path.dirname(dest), { recursive: true });
        fs.copyFileSync(src, dest);
        exportCopied++;
      }
    }

    const store = openStore();
    // Generated markdown on disk was written from the store being replaced. Carry over its file hashes
    // so regeneration overwrites those files quietly; real hand edits still get backed up and flagged.
    const previous = path.join(preRestoreDir, path.basename(dbPath));
    if (fs.existsSync(previous)) {
      const old = new Database(previous, { readonly: true });
      try {
        for (const m of old.query("SELECT key, value FROM meta WHERE key LIKE 'projection_hash:%'").all() as { key: string; value: string }[]) {
          store.setMeta(m.key, m.value);
        }
      } finally {
        old.close();
      }
    }
    const vault = resolveVaultPath();
    let rebuilt = 0;
    for (const project of knownProjects(store, vault)) {
      try {
        projectProject(project, vault);
        rebuilt++;
      } catch {}
    }
    return { applied: true, manifest, current, preRestoreDir, exportCopied, exportSkipped, configKept, rebuilt };
  } finally {
    fs.rmSync(dir, { recursive: true, force: true });
  }
}
