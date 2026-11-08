import * as fs from "node:fs";
import * as os from "node:os";
import * as path from "node:path";
import { PROJECT_NAME_RE } from "./security.ts";
import { openStore } from "./store.ts";
import { initProject } from "./vault.ts";
import { resolveVaultPath } from "./paths.ts";

export interface SupervisorConfig {
  autostart?: boolean;
  max_cycles?: number;
  max_minutes?: number;
  claim_ttl_s?: number;
  executor?: string;
}

export interface ProjectToml {
  id: string;
  name: string;
  goal?: { description?: string; check?: string };
  supervisor?: SupervisorConfig;
}

export const PROJECT_TOML = path.join(".narada", "project.toml");
const MAX_FILE_BYTES = 64 * 1024;
const TOP_KEYS = new Set(["id", "name", "goal", "supervisor"]);
const SUPERVISOR_LIMITS = { max_cycles: 100_000, max_minutes: 525_600, claim_ttl_s: 86_400 } as const;
const SUPERVISOR_KEYS = new Set(["autostart", "executor", ...Object.keys(SUPERVISOR_LIMITS)]);

export const DEFAULT_SUPERVISOR_CONFIG: Required<SupervisorConfig> = {
  autostart: false,
  max_cycles: 20,
  max_minutes: 240,
  claim_ttl_s: 900,
  executor: "codex",
};

// Bun.TOML mis-decodes some escapes (\t comes back as a form feed, \u fails), so control characters are rejected outright.
function str(v: unknown, label: string, max: number): string {
  if (typeof v !== "string") throw new Error(`project.toml: ${label} must be a string`);
  if (v.length > max) throw new Error(`project.toml: ${label} is too long (max ${max} characters)`);
  if (/[\u0000-\u001f\u007f]/.test(v)) throw new Error(`project.toml: ${label} must be a single line without control characters`);
  return v;
}

function table(v: unknown, label: string): Record<string, unknown> {
  if (typeof v !== "object" || v === null || Array.isArray(v)) throw new Error(`project.toml: [${label}] must be a table`);
  return v as Record<string, unknown>;
}

export function validateProjectToml(raw: unknown): ProjectToml {
  const top = table(raw, "root");
  for (const key of Object.keys(top)) {
    if (!TOP_KEYS.has(key)) throw new Error(`project.toml: unknown key "${key}"`);
  }
  const id = str(top.id, "id", 64);
  if (!PROJECT_NAME_RE.test(id)) throw new Error(`project.toml: id ${JSON.stringify(id)} is not a valid project name`);
  const out: ProjectToml = { id, name: top.name === undefined ? id : str(top.name, "name", 200) };
  if (top.goal !== undefined) {
    const g = table(top.goal, "goal");
    out.goal = {};
    if (g.description !== undefined) out.goal.description = str(g.description, "goal.description", 2000);
    if (g.check !== undefined) out.goal.check = str(g.check, "goal.check", 1000);
  }
  if (top.supervisor !== undefined) {
    const s = table(top.supervisor, "supervisor");
    for (const key of Object.keys(s)) {
      if (!SUPERVISOR_KEYS.has(key)) throw new Error(`project.toml: unknown supervisor key "${key}"`);
    }
    out.supervisor = {};
    if (s.autostart !== undefined) {
      if (typeof s.autostart !== "boolean") {
        throw new Error("project.toml: supervisor.autostart must be a boolean");
      }
      out.supervisor.autostart = s.autostart;
    }
    if (s.executor !== undefined) {
      out.supervisor.executor = str(s.executor, "supervisor.executor", 64);
    }
    for (const key of Object.keys(SUPERVISOR_LIMITS) as (keyof typeof SUPERVISOR_LIMITS)[]) {
      const v = s[key];
      if (v === undefined) continue;
      if (typeof v !== "number" || !Number.isInteger(v) || v < 1 || v > SUPERVISOR_LIMITS[key]) {
        throw new Error(`project.toml: supervisor.${key} must be an integer between 1 and ${SUPERVISOR_LIMITS[key]}`);
      }
      out.supervisor[key] = v;
    }
  }
  return out;
}

export function parseProjectToml(input: string | Record<string, unknown>, label: string = PROJECT_TOML): ProjectToml {
  if (typeof input !== "string") return validateProjectToml(input);
  let parsed: unknown;
  try {
    parsed = Bun.TOML.parse(input);
  } catch (err: any) {
    throw new Error(`project.toml: ${label} is not valid TOML (${err?.message || err})`);
  }
  return validateProjectToml(parsed);
}

export function readProjectToml(root: string): ProjectToml | null {
  const file = path.join(root, PROJECT_TOML);
  let text: string;
  try {
    if (fs.statSync(file).size > MAX_FILE_BYTES) throw new Error(`project.toml: file is larger than ${MAX_FILE_BYTES} bytes`);
    text = fs.readFileSync(file, "utf-8");
  } catch (err: any) {
    if (err?.code === "ENOENT") return null;
    throw err;
  }
  return parseProjectToml(text, file);
}

export function serializeProjectToml(data: ProjectToml): string {
  const d = validateProjectToml(data);
  const q = (s: string) => `"${s.replace(/\\/g, "\\\\").replace(/"/g, '\\"')}"`;
  const lines = [`id = ${q(d.id)}`, `name = ${q(d.name)}`];
  if (d.goal) {
    lines.push("", "[goal]");
    if (d.goal.description !== undefined) lines.push(`description = ${q(d.goal.description)}`);
    if (d.goal.check !== undefined) lines.push(`check = ${q(d.goal.check)}`);
  }
  if (d.supervisor) {
    lines.push("", "[supervisor]");
    for (const [k, v] of Object.entries(d.supervisor)) {
      if (v !== undefined) {
        if (typeof v === "string") lines.push(`${k} = ${q(v)}`);
        else lines.push(`${k} = ${v}`);
      }
    }
  }
  return `${lines.join("\n")}\n`;
}

export function writeProjectToml(root: string, data: ProjectToml, opts: { overwrite?: boolean } = {}): string {
  const file = path.join(root, PROJECT_TOML);
  const text = serializeProjectToml(data);
  fs.mkdirSync(path.dirname(file), { recursive: true });
  try {
    fs.writeFileSync(file, text, { flag: opts.overwrite ? "w" : "wx" });
  } catch (err: any) {
    if (err?.code === "EEXIST") throw new Error(`${file} already exists; not overwriting`);
    throw err;
  }
  return file;
}

export function sanitizeProjectId(dirName: string): string {
  const id = dirName
    .replace(/[^A-Za-z0-9 ._-]+/g, "-")
    .replace(/^[^A-Za-z0-9]+/, "")
    .slice(0, 64)
    .replace(/[ .-]+$/, "");
  return id || "project";
}

export function expandHome(p: string): string {
  if (p === "~") return os.homedir();
  return p.startsWith("~/") ? path.join(os.homedir(), p.slice(2)) : p;
}

export function looksLikePath(arg: string): boolean {
  if (/^(\/|\.\/|\.\.\/|~)/.test(arg)) return true;
  try {
    return fs.statSync(arg).isDirectory();
  } catch {
    return false;
  }
}

export function initRepoProject(dirArg: string, opts: { goal?: string; vaultPath?: string } = {}): {
  root: string;
  id: string;
  tomlCreated: boolean;
  projectPath: string;
} {
  const root = path.resolve(expandHome(dirArg));
  if (!fs.existsSync(root) || !fs.statSync(root).isDirectory()) throw new Error(`"${root}" is not an existing directory.`);
  const existing = readProjectToml(root);
  const id = existing?.id ?? sanitizeProjectId(path.basename(root));
  if (!existing) {
    writeProjectToml(root, {
      id,
      name: path.basename(root),
      goal: { description: opts.goal || "Project initialized by narada" },
      supervisor: { autostart: DEFAULT_SUPERVISOR_CONFIG.autostart },
    });
  }
  const goal = existing?.goal?.description || opts.goal || "Project initialized by narada";
  const init = initProject({ projectName: id, goal, vaultPath: opts.vaultPath ?? resolveVaultPath() });
  const store = openStore();
  const known = store.getProject(id);
  if (!known) store.registerProject(id, root);
  else if (known.rootPath !== root) throw new Error(`Project "${id}" is already registered at ${known.rootPath}; edit .narada/project.toml to pick another id.`);
  return { root, id, tomlCreated: !existing, projectPath: init.path };
}
