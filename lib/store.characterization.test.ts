import { afterEach, beforeEach, describe, expect, test } from "bun:test";
import * as fs from "node:fs";
import * as os from "node:os";
import * as path from "node:path";
import { Store } from "./store.ts";

const tmp = (p: string) => fs.mkdtempSync(path.join(os.tmpdir(), p));
const STATUS_EVENTS = ["blocked", "needs_review", "done", "progress", "cycle_started", "artifact", "handoff"];

/**
 * Pre-refactor attention() from origin/main lib/store.ts (per-project SQL).
 * Copied into the test as the reference; product code is not used here.
 */
function attentionReference(store: Store): { project: string; reasons: string[] }[] {
  const db = (store as unknown as { db: { query: Function; sweepExpired?: Function } }).db;
  (store as unknown as { sweepExpired: () => void }).sweepExpired();
  const projects = db
    .query("SELECT project FROM events UNION SELECT project FROM issues UNION SELECT project FROM tasks ORDER BY project")
    .all() as { project: string }[];
  const out: { project: string; reasons: string[] }[] = [];
  for (const { project } of projects) {
    if (store.isArchived(project)) continue;
    const reasons: string[] = [];
    const last = db
      .query(`SELECT type FROM events WHERE project = ? AND type IN (${STATUS_EVENTS.map(() => "?").join(",")}) ORDER BY id DESC LIMIT 1`)
      .get(project, ...STATUS_EVENTS) as { type: string } | null;
    if (last?.type === "blocked") reasons.push("blocked");
    if (last?.type === "needs_review") reasons.push("needs_review");
    const open = db
      .query("SELECT severity, COUNT(*) AS n FROM issues WHERE project = ? AND status = 'open' AND severity IN ('warn','error') GROUP BY severity")
      .all(project) as { severity: string; n: number }[];
    for (const o of open) reasons.push(`${o.n} open ${o.severity} issue${o.n === 1 ? "" : "s"}`);
    if (reasons.length) out.push({ project, reasons });
  }
  return out;
}

describe("characterization: attention vs pre-refactor queries", () => {
  let dir: string;
  let store: Store;
  beforeEach(() => {
    dir = tmp("narada-char-attn-");
    store = new Store(path.join(dir, "narada.db"));
  });
  afterEach(() => {
    store.close();
    fs.rmSync(dir, { recursive: true, force: true });
  });

  test("archived, blocked, needs_review, issues, ties, and mixed reasons match reference", () => {
    store.appendEvent({ project: "Archived", actor: "a", type: "blocked", summary: "gone" });
    store.setMeta("archived:Archived", "1");

    store.appendEvent({ project: "Alpha", actor: "a", type: "blocked", summary: "stuck" });
    store.appendEvent({ project: "Beta", actor: "a", type: "needs_review", summary: "look" });
    store.appendEvent({ project: "Gamma", actor: "a", type: "progress", summary: "ok" });
    store.openIssue({ project: "Gamma", severity: "warn", title: "warn-1", actor: "a" });
    store.openIssue({ project: "Gamma", severity: "warn", title: "warn-2", actor: "a" });
    store.openIssue({ project: "Gamma", severity: "error", title: "err-1", actor: "a" });
    store.openIssue({ project: "Gamma", severity: "info", title: "fyi", actor: "a" });

    store.appendEvent({ project: "Tied-A", actor: "a", type: "blocked", summary: "a" });
    store.appendEvent({ project: "Tied-B", actor: "a", type: "blocked", summary: "b" });

    store.appendEvent({ project: "Mixed", actor: "a", type: "blocked", summary: "and issues" });
    store.openIssue({ project: "Mixed", severity: "error", title: "e", actor: "a" });

    store.appendEvent({ project: "Quiet", actor: "a", type: "progress", summary: "fine" });

    const got = store.attention();
    const want = attentionReference(store);
    expect(got).toEqual(want);
    expect(got.map((r) => r.project)).toEqual([...got.map((r) => r.project)].sort());
    expect(got.find((r) => r.project === "Archived")).toBeUndefined();
    expect(got.find((r) => r.project === "Quiet")).toBeUndefined();
    expect(got.find((r) => r.project === "Alpha")?.reasons).toEqual(["blocked"]);
    expect(got.find((r) => r.project === "Beta")?.reasons).toEqual(["needs_review"]);
  });
});

describe("characterization: listEvents parsePayload", () => {
  let dir: string;
  let store: Store;
  beforeEach(() => {
    dir = tmp("narada-char-ev-");
    store = new Store(path.join(dir, "narada.db"));
  });
  afterEach(() => {
    store.close();
    fs.rmSync(dir, { recursive: true, force: true });
  });

  test("parsePayload:false matches parsed rows minus payload", () => {
    store.appendEvent({
      project: "P",
      actor: "a",
      type: "progress",
      summary: "hello",
      payload: { k: 1, nested: { x: "y" } },
    });
    const full = store.listEvents();
    const brief = store.listEvents({ parsePayload: false });
    expect(brief).toHaveLength(full.length);
    for (let i = 0; i < full.length; i++) {
      const { payload: _p, ...rest } = full[i]!;
      expect(brief[i]).toEqual({ ...rest, payload: undefined });
    }
  });
});
