// Session write-back. A learning is recorded from an explicit labeled line in a
// commit the session already made (Decision, Dead end, Gotcha), plus the
// directories that commit wrote. Commit subjects and transcript prose are not
// learnings: those formats were checked and have no learning field.
import { createHash } from "node:crypto";
import { spawnSync } from "node:child_process";
import * as fs from "node:fs";
import * as path from "node:path";
import type { Store } from "./store.ts";

const LINE_MAX = 240;

export interface Learning {
  id: string;
  project: string;
  type: "decision" | "dead_end" | "gotcha" | "module_map";
  text: string;
  files: string[];
  source: string;
}

function git(repo: string, args: string[]): string | null {
  const env: NodeJS.ProcessEnv = {};
  for (const [k, v] of Object.entries(process.env)) {
    if (!k.startsWith("GIT_")) env[k] = v;
  }
  const res = spawnSync("git", args, { cwd: repo, env, encoding: "utf-8" });
  if (res.status !== 0) return null;
  return res.stdout.replace(/\n$/, "");
}

function oneLine(s: string): string {
  const t = s.replace(/\s+/g, " ").trim();
  return t.length > LINE_MAX ? `${t.slice(0, LINE_MAX - 1)}…` : t;
}

function fileHash(repo: string, rel: string): string | null {
  if (!rel || rel.startsWith("/") || rel.split("/").includes("..")) return null;
  const full = path.join(repo, rel);
  const relCheck = path.relative(repo, full);
  if (relCheck.startsWith("..") || path.isAbsolute(relCheck)) return null;
  try {
    return createHash("sha256").update(fs.readFileSync(full)).digest("hex");
  } catch {
    return null;
  }
}

const LABELS: Record<string, Learning["type"]> = {
  Decision: "decision",
  "Dead end": "dead_end",
  Gotcha: "gotcha",
};

/** Explicit labeled lines only. A subject is not one of these. */
export function labeledLines(commitBody: string): { type: Learning["type"]; text: string }[] {
  const out: { type: Learning["type"]; text: string }[] = [];
  for (const line of commitBody.split("\n")) {
    const m = /^(Decision|Dead end|Gotcha):\s+(\S.*)$/.exec(line.trim());
    if (!m) continue;
    const type = LABELS[m[1]!];
    if (type) out.push({ type, text: oneLine(m[2]!) });
  }
  return out;
}

/** Decision lines only. A subject, even one that says "decision", is not one. */
export function decisionLines(commitBody: string): string[] {
  return labeledLines(commitBody).filter((l) => l.type === "decision").map((l) => l.text);
}

function wroteDirs(files: string[]): string {
  const dirs = [...new Set(files.map((rel) => (rel.includes("/") ? `${rel.split("/")[0]}/` : rel)))].sort();
  return `Wrote ${dirs.join(", ")}.`;
}

export function captureCommitDecisions(opts: { repo: string; store: Store; project: string; sinceSha: string }): number {
  if (!opts.sinceSha) return 0;
  const shas = git(opts.repo, ["log", `${opts.sinceSha}..HEAD`, "--format=%H"]);
  if (!shas) return 0;
  let n = 0;
  for (const sha of shas.split("\n").map((s) => s.trim()).filter(Boolean)) {
    const body = git(opts.repo, ["show", "-s", "--format=%B", sha]) ?? "";
    const names = git(opts.repo, ["show", "--name-only", "--format=", sha]) ?? "";
    const files = names.split("\n").map((s) => s.trim()).filter(Boolean).sort();
    const hashes: Record<string, string> = {};
    for (const rel of files) {
      const hash = fileHash(opts.repo, rel);
      if (hash) hashes[rel] = hash;
    }
    const tied = Object.keys(hashes).sort();
    if (tied.length === 0) continue;
    const rows: { type: Learning["type"]; text: string }[] = [
      ...labeledLines(body),
      { type: "module_map", text: wroteDirs(tied) },
    ];
    for (const row of rows) {
      const id = createHash("sha256").update(`${opts.project}\0${row.type}\0${row.text}\0${tied.join("\0")}`).digest("hex").slice(0, 16);
      opts.store.db
        .query(
          "INSERT OR IGNORE INTO learnings (id, project, type, text, files, file_hashes, source, created_ts) VALUES (?, ?, ?, ?, ?, ?, ?, ?)",
        )
        .run(id, opts.project, row.type, row.text, JSON.stringify(tied), JSON.stringify(hashes), `commit:${sha}`, new Date(0).toISOString());
      n++;
    }
  }
  return n;
}

/** Learnings whose tied files still match the bytes recorded at session end. Expired rows are removed. */
export function activeLearnings(store: Store, project: string, repo: string): Learning[] {
  const rows = store.db.query("SELECT * FROM learnings WHERE project = ? ORDER BY id").all(project) as {
    id: string;
    type: string;
    text: string;
    files: string;
    file_hashes: string;
    source: string;
  }[];
  const live: Learning[] = [];
  for (const row of rows) {
    let files: string[] = [];
    let hashes: Record<string, string> = {};
    try {
      files = JSON.parse(row.files);
      hashes = JSON.parse(row.file_hashes);
    } catch {
      store.db.query("DELETE FROM learnings WHERE id = ?").run(row.id);
      continue;
    }
    const fresh = files.every((rel) => fileHash(repo, rel) === hashes[rel]);
    const type = row.type;
    const known = type === "decision" || type === "dead_end" || type === "gotcha" || type === "module_map";
    if (!fresh || !known) {
      store.db.query("DELETE FROM learnings WHERE id = ?").run(row.id);
      continue;
    }
    live.push({ id: row.id, project, type, text: row.text, files, source: row.source });
  }
  return live;
}
