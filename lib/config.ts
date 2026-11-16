import * as fs from "node:fs";
import * as os from "node:os";
import * as path from "node:path";

export const VALID_PROJECTIONS = ["store", "vault", "dual", "off"] as const;
export type ProjectionMode = (typeof VALID_PROJECTIONS)[number];

export interface NaradaConfig {
  export_dir?: string;
  projection?: ProjectionMode;
  open_command?: string;
  obsidian_vault?: string;
  port?: number;
  bun_path?: string;
  narada_path?: string;
  /** Owner-editable map: folder name (case-insensitive) -> project name. Used by the token report for folders that no longer exist. Empty by default. */
  project_aliases?: Record<string, string>;
}

export const DEFAULT_PORT = 4040;
export const LEGACY_ICLOUD_DOC_REL = "Library/Mobile Documents/iCloud~md~obsidian/Documents";
export const LEGACY_PROJECTS_DIR_NAME = "My Projects";

const MAX_CONFIG_BYTES = 64 * 1024;
const CONFIG_KEYS = new Set([
  "export_dir",
  "projection",
  "open_command",
  "obsidian_vault",
  "port",
  "bun_path",
  "narada_path",
  "project_aliases",
]);

function checkString(v: unknown, key: string, max = 2000): string {
  if (typeof v !== "string") {
    throw new Error(`config.toml: ${key} must be a string`);
  }
  if (v.trim() === "") {
    throw new Error(`config.toml: ${key} must not be empty`);
  }
  if (v.length > max) {
    throw new Error(`config.toml: ${key} is too long (max ${max} characters)`);
  }
  if (/[\u0000-\u001f\u007f]/.test(v)) {
    throw new Error(`config.toml: ${key} must not contain control characters`);
  }
  return v;
}

export function validateConfig(raw: unknown): NaradaConfig {
  if (typeof raw !== "object" || raw === null || Array.isArray(raw)) {
    throw new Error("config.toml: root must be a TOML table");
  }
  const obj = raw as Record<string, unknown>;
  for (const key of Object.keys(obj)) {
    if (!CONFIG_KEYS.has(key)) {
      throw new Error(`config.toml: unknown key "${key}"`);
    }
  }

  const out: NaradaConfig = {};

  if (obj.export_dir !== undefined) {
    out.export_dir = checkString(obj.export_dir, "export_dir");
  }
  if (obj.projection !== undefined) {
    const p = checkString(obj.projection, "projection", 32);
    if (!(VALID_PROJECTIONS as readonly string[]).includes(p)) {
      throw new Error(`config.toml: projection must be one of ${VALID_PROJECTIONS.map((x) => `"${x}"`).join(", ")}`);
    }
    out.projection = p as ProjectionMode;
  }
  if (obj.open_command !== undefined) {
    out.open_command = checkString(obj.open_command, "open_command");
  }
  if (obj.obsidian_vault !== undefined) {
    out.obsidian_vault = checkString(obj.obsidian_vault, "obsidian_vault");
  }
  if (obj.port !== undefined) {
    const port = obj.port;
    if (typeof port !== "number" || !Number.isInteger(port) || port < 1 || port > 65535) {
      throw new Error("config.toml: port must be an integer between 1 and 65535");
    }
    out.port = port;
  }
  if (obj.bun_path !== undefined) {
    out.bun_path = checkString(obj.bun_path, "bun_path");
  }
  if (obj.narada_path !== undefined) {
    out.narada_path = checkString(obj.narada_path, "narada_path");
  }
  if (obj.project_aliases !== undefined) {
    const t = obj.project_aliases;
    if (typeof t !== "object" || t === null || Array.isArray(t)) throw new Error("config.toml: project_aliases must be a table of folder name = project name");
    const aliases: Record<string, string> = {};
    for (const [k, v] of Object.entries(t as Record<string, unknown>)) {
      aliases[checkString(k, "project_aliases key", 64).toLowerCase()] = checkString(v, `project_aliases.${k}`, 64);
    }
    if (Object.keys(aliases).length > 0) out.project_aliases = aliases;
  }

  return out;
}

export function serializeConfig(cfg: NaradaConfig): string {
  const valid = validateConfig(cfg);
  const q = (s: string) => `"${s.replace(/\\/g, "\\\\").replace(/"/g, '\\"')}"`;
  const lines: string[] = [];
  if (valid.export_dir !== undefined) lines.push(`export_dir = ${q(valid.export_dir)}`);
  if (valid.projection !== undefined) lines.push(`projection = ${q(valid.projection)}`);
  if (valid.open_command !== undefined) lines.push(`open_command = ${q(valid.open_command)}`);
  if (valid.obsidian_vault !== undefined) lines.push(`obsidian_vault = ${q(valid.obsidian_vault)}`);
  if (valid.port !== undefined) lines.push(`port = ${valid.port}`);
  if (valid.bun_path !== undefined) lines.push(`bun_path = ${q(valid.bun_path)}`);
  if (valid.narada_path !== undefined) lines.push(`narada_path = ${q(valid.narada_path)}`);
  if (valid.project_aliases) {
    lines.push("", "[project_aliases]");
    for (const [k, v] of Object.entries(valid.project_aliases).sort(([a], [b]) => (a < b ? -1 : 1))) lines.push(`${q(k)} = ${q(v)}`);
  }
  return lines.length > 0 ? `${lines.join("\n")}\n` : "";
}

export function configPath(
  env: NodeJS.ProcessEnv = process.env,
  home: string = os.homedir(),
): string {
  const base = env.NARADA_HOME || path.join(home, ".narada");
  return path.join(base, "config.toml");
}

export function loadConfig(
  env: NodeJS.ProcessEnv = process.env,
  home: string = os.homedir(),
): NaradaConfig {
  const file = configPath(env, home);
  let text: string;
  try {
    const st = fs.statSync(file);
    if (st.size > MAX_CONFIG_BYTES) {
      throw new Error(`config.toml: file is larger than ${MAX_CONFIG_BYTES} bytes`);
    }
    text = fs.readFileSync(file, "utf-8");
  } catch (err: any) {
    if (err?.code === "ENOENT") return {};
    throw err;
  }
  if (text.trim() === "") return {};
  let parsed: unknown;
  try {
    parsed = Bun.TOML.parse(text);
  } catch (err: any) {
    throw new Error(`config.toml: ${file} is not valid TOML (${err?.message || err})`);
  }
  return validateConfig(parsed);
}

export function writeConfig(
  cfg: NaradaConfig,
  env: NodeJS.ProcessEnv = process.env,
  home: string = os.homedir(),
): string {
  const file = configPath(env, home);
  const dir = path.dirname(file);
  const text = serializeConfig(cfg);
  fs.mkdirSync(dir, { recursive: true, mode: 0o700 });
  try {
    fs.chmodSync(dir, 0o700);
  } catch {}
  const tmp = `${file}.tmp.${process.pid}.${Date.now()}.${Math.random().toString(36).slice(2, 8)}`;
  fs.writeFileSync(tmp, text, { mode: 0o600 });
  fs.chmodSync(tmp, 0o600);
  fs.renameSync(tmp, file);
  fs.chmodSync(file, 0o600);
  return file;
}

export function migrateLegacyVaultIfNeeded(
  env: NodeJS.ProcessEnv = process.env,
  home: string = os.homedir(),
): { migrated: boolean; path?: string } {
  const file = configPath(env, home);
  if (fs.existsSync(file)) {
    return { migrated: false };
  }
  const icloudDocRoot = path.join(home, LEGACY_ICLOUD_DOC_REL);
  const legacyProjectsDir = path.join(icloudDocRoot, LEGACY_PROJECTS_DIR_NAME);
  try {
    if (!fs.statSync(legacyProjectsDir).isDirectory()) {
      return { migrated: false };
    }
  } catch {
    return { migrated: false };
  }
  // Someone already living in the new default export dir must not be silently moved back.
  try {
    const current = path.join(home, ".narada", "export", LEGACY_PROJECTS_DIR_NAME);
    const hasProjects = fs.readdirSync(current, { withFileTypes: true }).some((e) => e.isDirectory() && !e.name.startsWith("."));
    if (hasProjects) return { migrated: false };
  } catch {}
  writeConfig(
    {
      export_dir: icloudDocRoot,
    },
    env,
    home,
  );
  return { migrated: true, path: icloudDocRoot };
}

export function resolveBunBin(
  env: NodeJS.ProcessEnv = process.env,
  home: string = os.homedir(),
  execPath: string = process.execPath,
): string {
  if (env.NARADA_BUN_BIN) return env.NARADA_BUN_BIN;
  const cfg = loadConfig(env, home);
  if (cfg.bun_path) return cfg.bun_path;
  const whichBun = env.PATH !== undefined ? Bun.which("bun", { PATH: env.PATH }) : Bun.which("bun");
  if (whichBun) return whichBun;
  if (execPath && /(?:^|[\\/])bun(?:\.exe)?$/i.test(execPath)) {
    return execPath;
  }
  return path.join(home, ".bun/bin/bun");
}

export function resolveNaradaBin(
  env: NodeJS.ProcessEnv = process.env,
  home: string = os.homedir(),
): string {
  if (env.NARADA_BIN) return env.NARADA_BIN;
  const cfg = loadConfig(env, home);
  if (cfg.narada_path) return cfg.narada_path;
  const whichNarada = env.PATH !== undefined ? Bun.which("narada", { PATH: env.PATH }) : Bun.which("narada");
  if (whichNarada) return whichNarada;
  return path.join(home, ".local/bin/narada");
}
