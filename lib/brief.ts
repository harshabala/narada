// The project brief: one short, fixed-shape document per project with a hard token budget.
// Pure function of its inputs: identical inputs give identical bytes (no timestamps, no "ago", no random order).
import { createHash } from "node:crypto";
import * as fs from "node:fs";
import * as path from "node:path";
import { readProjectToml } from "./project.ts";
import type { Store } from "./store.ts";

export const BRIEF_BUDGET_TOKENS = 2000;
const LINE_MAX = 240;

/** Estimate, not a tokenizer: UTF-8 bytes / 4, rounded up. Deliberately a little pessimistic for prose. */
export const estimateTokens = (s: string): number => Math.ceil(Buffer.byteLength(s, "utf8") / 4);

export interface BriefInputs {
  project: string;
  purpose: string | null;
  layout: string[];
  build: string[];
  decisions: string[];
  deadEnds: string[];
  inFlight: string[];
  openQuestions: string[];
}

// Share of the budget each section may use; the rest is headings and footer.
const SECTIONS: { key: keyof Omit<BriefInputs, "project">; title: string; cap: number; empty: string }[] = [
  { key: "purpose", title: "Purpose", cap: 300, empty: "No purpose statement found in PRODUCT.md, README.md, AGENTS.md or the project goal." },
  { key: "layout", title: "Layout map", cap: 450, empty: "No repository registered for this project." },
  { key: "build", title: "How to build and test", cap: 250, empty: "No build or test commands found." },
  { key: "decisions", title: "Decisions and why", cap: 450, empty: "None recorded (docs/decisions/*.md)." },
  { key: "deadEnds", title: "Dead ends", cap: 150, empty: "None recorded yet." },
  { key: "inFlight", title: "In flight", cap: 250, empty: "Nothing in flight." },
  { key: "openQuestions", title: "Open questions", cap: 150, empty: "None recorded." },
];

const oneLine = (s: string, max = LINE_MAX): string => {
  const t = s.replace(/\s+/g, " ").trim();
  return t.length > max ? `${t.slice(0, max - 1)}…` : t;
};

function renderSection(lines: string[], cap: number): string[] {
  const out: string[] = [];
  let used = 0;
  for (let i = 0; i < lines.length; i++) {
    const cost = estimateTokens(lines[i]! + "\n");
    const more = lines.length - i - 1;
    // Keep room for the "(+N more)" marker once something is cut.
    if (used + cost > cap - (more > 0 ? 8 : 0)) {
      out.push(`(+${lines.length - i} more; ask Narada or read the source)`);
      return out;
    }
    out.push(lines[i]!);
    used += cost;
  }
  return out;
}

export function buildBrief(inputs: BriefInputs, budget: number = BRIEF_BUDGET_TOKENS): string {
  const id = createHash("sha256").update(JSON.stringify(inputs)).digest("hex").slice(0, 12);
  const render = (scale: number): string => {
    const parts: string[] = [
      `# Project brief: ${oneLine(inputs.project, 64)}`,
      `Built by Narada from the repo and its records. Budget ${budget} tokens (estimated as bytes/4). Trust it; read code only for what it does not cover.`,
    ];
    for (const s of SECTIONS) {
      const raw = s.key === "purpose" ? (inputs.purpose ? inputs.purpose.split("\n") : []) : (inputs[s.key] as string[]);
      const lines = raw.map((l) => oneLine(l)).filter(Boolean);
      const body = renderSection(lines, Math.floor(s.cap * scale));
      parts.push("", `## ${s.title}`, ...(body.length ? body : [s.empty]));
    }
    parts.push("", `brief-id: ${id}`);
    return parts.join("\n") + "\n";
  };
  // Hard budget: shrink every section's share until the whole document fits.
  for (let scale = 1; scale > 0.05; scale -= 0.05) {
    const text = render(scale);
    if (estimateTokens(text) <= budget) return text;
  }
  throw new Error(`Brief cannot fit in ${budget} tokens`);
}

// ---------- Gathering inputs (read-only) ----------

const read = (file: string, max = 256 * 1024): string | null => {
  try {
    const st = fs.statSync(file);
    if (!st.isFile() || st.size > max) return null;
    return fs.readFileSync(file, "utf8");
  } catch {
    return null;
  }
};

/** Lines of the first section whose heading matches, up to the next heading of the same or higher level. */
function sectionOf(md: string, heading: RegExp): string[] | null {
  const lines = md.split("\n");
  const start = lines.findIndex((l) => /^#{1,6}\s/.test(l) && heading.test(l));
  if (start < 0) return null;
  const level = /^(#+)/.exec(lines[start]!)![1]!.length;
  const out: string[] = [];
  for (const l of lines.slice(start + 1)) {
    const m = /^(#+)\s/.exec(l);
    if (m && m[1]!.length <= level) break;
    out.push(l);
  }
  return out;
}

const firstParagraph = (lines: string[]): string | null => {
  const para: string[] = [];
  for (const l of lines) {
    const t = l.trim();
    if (!t || t.startsWith("<!--")) {
      if (para.length) break;
      continue;
    }
    if (t.startsWith("#") || t.startsWith("```") || t.startsWith("|")) {
      if (para.length) break;
      continue;
    }
    para.push(t);
  }
  return para.length ? para.join(" ") : null;
};

const bullets = (lines: string[]): string[] =>
  lines.map((l) => l.trim()).filter((l) => /^([-*]|\d+\.)\s/.test(l)).map((l) => l.replace(/^([-*]|\d+\.)\s+/, "").replace(/\*\*/g, ""));

function trackedFiles(root: string): string[] | null {
  const r = Bun.spawnSync(["git", "-C", root, "ls-files", "-z"], { stdout: "pipe", stderr: "ignore", env: { ...process.env, GIT_OPTIONAL_LOCKS: "0" } });
  if (r.exitCode !== 0) return null;
  return r.stdout.toString().split("\0").filter(Boolean);
}

function layoutOf(root: string): string[] {
  let files = trackedFiles(root);
  if (!files) {
    files = [];
    const skip = new Set(["node_modules", ".git", ".build", "dist", "out"]);
    const walk = (dir: string, depth: number) => {
      for (const e of fs.readdirSync(dir, { withFileTypes: true }).sort((a, b) => (a.name < b.name ? -1 : 1))) {
        if (skip.has(e.name)) continue;
        const rel = path.relative(root, path.join(dir, e.name));
        if (e.isDirectory() && depth < 3) walk(path.join(dir, e.name), depth + 1);
        else if (e.isFile()) files!.push(rel);
      }
    };
    try {
      walk(root, 0);
    } catch {}
  }
  const dirs = new Map<string, number>();
  const top: string[] = [];
  for (const f of files) {
    const i = f.indexOf("/");
    if (i < 0) top.push(f);
    else dirs.set(f.slice(0, i), (dirs.get(f.slice(0, i)) ?? 0) + 1);
  }
  const lines = [...dirs.entries()]
    .filter(([d]) => !d.startsWith("."))
    .sort((a, b) => (a[0] < b[0] ? -1 : 1))
    .map(([d, n]) => `${d}/ (${n} files)`);
  const keyFiles = top.filter((f) => !f.startsWith(".") && !/lock/i.test(f)).sort();
  if (keyFiles.length) lines.push(`top level: ${keyFiles.join(", ")}`);
  return lines;
}

function buildOf(root: string, goalCheck: string | undefined): string[] {
  const out: string[] = [];
  const pkgText = read(path.join(root, "package.json"));
  if (pkgText) {
    let scripts: Record<string, string> = {};
    try {
      scripts = JSON.parse(pkgText).scripts ?? {};
    } catch {}
    const runner = fs.existsSync(path.join(root, "bun.lock")) || fs.existsSync(path.join(root, "bun.lockb")) ? "bun run"
      : fs.existsSync(path.join(root, "pnpm-lock.yaml")) ? "pnpm run"
      : fs.existsSync(path.join(root, "yarn.lock")) ? "yarn"
      : "npm run";
    for (const name of ["test", "build", "typecheck", "lint", "ci", "dev", "start"]) {
      if (typeof scripts[name] === "string") out.push(`${runner} ${name}: ${scripts[name]}`);
    }
  }
  if (fs.existsSync(path.join(root, "menubar", "Package.swift")) || fs.existsSync(path.join(root, "Package.swift"))) out.push("Swift package: swift build, swift test");
  if (fs.existsSync(path.join(root, "Cargo.toml"))) out.push("Rust: cargo build, cargo test");
  if (fs.existsSync(path.join(root, "go.mod"))) out.push("Go: go build ./..., go test ./...");
  if (goalCheck) out.push(`Goal check: ${goalCheck}`);
  return out;
}

function decisionsOf(root: string): string[] {
  const dir = path.join(root, "docs", "decisions");
  let names: string[] = [];
  try {
    names = fs.readdirSync(dir).filter((n) => n.endsWith(".md")).sort();
  } catch {}
  const out: string[] = [];
  for (const n of names) {
    const md = read(path.join(dir, n));
    if (!md) continue;
    const title = /^#\s+(.+)$/m.exec(md)?.[1]?.replace(/^Decision:\s*/i, "") ?? n;
    const why = firstParagraph(sectionOf(md, /^#{2,6}\s+(decision|why|reason|rationale)/i) ?? []);
    const status = /^\*\*Status:\*\*\s*(.+)$/m.exec(md)?.[1];
    out.push(`${title}${why ? ` -- ${why}` : status ? ` (${status})` : ""}`);
  }
  return out;
}

const DOCS = ["PRODUCT.md", "README.md", "AGENTS.md", "CLAUDE.md"];

export function gatherBriefInputs(project: string, store: Store): BriefInputs {
  const row = store.getProject(project);
  const root = row?.rootPath && fs.existsSync(row.rootPath) ? row.rootPath : null;
  const toml = root ? safe(() => readProjectToml(root)) : null;
  const docs = root ? DOCS.map((d) => read(path.join(root, d))) : [];

  let purpose: string | null = null;
  if (root) {
    const product = docs[0];
    purpose = (product && firstParagraph(sectionOf(product, /^##\s+Product Purpose/i) ?? [])) || null;
    for (const d of [docs[1], docs[2], docs[3]]) {
      if (purpose) break;
      if (d) purpose = firstParagraph(d.split("\n").filter((l) => !/^\s*(!\[|\[!\[)/.test(l)));
    }
  }
  purpose ??= toml?.goal?.description ?? null;

  const deadEnds: string[] = [];
  const questions: string[] = [];
  for (const d of docs) {
    if (!d) continue;
    deadEnds.push(...bullets(sectionOf(d, /dead ends?|tried and failed/i) ?? []));
    questions.push(...bullets(sectionOf(d, /open questions?|needs the owner/i) ?? []));
  }
  for (const i of store.listIssues({ project, status: "open" })) questions.push(`(${i.severity}) ${i.title}`);

  const inFlight = store
    .listTasks(project)
    .filter((t) => t.status !== "done")
    .sort((a, b) => (a.id < b.id ? -1 : 1))
    .map((t) => `${t.id} [${t.status}] ${t.title}`);
  const handoff = store.db.query("SELECT actor, summary FROM events WHERE project = ? AND type = 'handoff' ORDER BY id DESC LIMIT 1").get(project) as { actor: string; summary: string } | null;
  if (handoff) inFlight.push(`last handoff (${handoff.actor}): ${handoff.summary}`);

  return {
    project,
    purpose,
    layout: root ? layoutOf(root) : [],
    build: root ? buildOf(root, toml?.goal?.check) : [],
    decisions: root ? decisionsOf(root) : [],
    deadEnds,
    inFlight,
    openQuestions: questions,
  };
}

function safe<T>(fn: () => T): T | null {
  try {
    return fn();
  } catch {
    return null;
  }
}

export function getBrief(project: string, store: Store, budget: number = BRIEF_BUDGET_TOKENS): { brief: string; tokens: number; budget: number } {
  const brief = buildBrief(gatherBriefInputs(project, store), budget);
  return { brief, tokens: estimateTokens(brief), budget };
}
