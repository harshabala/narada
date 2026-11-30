import { expect, test } from "bun:test";
import * as fs from "node:fs";
import * as os from "node:os";
import * as path from "node:path";
import { captureRecipe, settleRuns, successRate } from "./recipe-runs.ts";
import { Store } from "./store.ts";

function store(): Store {
  const dir = fs.mkdtempSync(path.join(os.tmpdir(), "narada-runs-"));
  return new Store(path.join(dir, "n.db"));
}

test("a reported assignment settles as report and done", () => {
  const db = store();
  const now = Date.parse("2026-11-30T12:00:00Z");
  db.db.query("INSERT INTO recipe_runs (id, recipe, project, agent, assignment_id, started_ts, match, outcome) VALUES ('run-1', 'security-pass', 'Narada', 'claude-code', 'as-1', ?1, 'none', 'unknown')").run(new Date(now - 1000).toISOString());
  const result = settleRuns(db, now, { reports: [{ assignmentId: "as-1", outcome: "done" }] });
  expect(result.find((row) => row.id === "run-1")).toMatchObject({ match: "report", outcome: "done" });
  expect(successRate(result)).toBe(1);
  db.close();
});

test("a time match is unknown and is not a success", () => {
  const db = store();
  const now = Date.parse("2026-11-30T12:00:00Z");
  db.db.query("INSERT INTO recipe_runs (id, recipe, project, agent, started_ts, match, outcome) VALUES ('run-2', 'security-pass', 'Narada', 'claude-code', ?1, 'none', 'unknown')").run(new Date(now - 25 * 60 * 60 * 1000).toISOString());
  const result = settleRuns(db, now, { sessions: [{ project: "Narada", agent: "claude-code", startedAt: new Date(now - 24 * 60 * 60 * 1000).toISOString(), marker: null }] });
  expect(result.find((row) => row.id === "run-2")).toMatchObject({ match: "time", outcome: "unknown" });
  expect(successRate(result)).toBe(0);
  db.close();
});

test("capture refuses to overwrite an existing draft", () => {
  const dir = fs.mkdtempSync(path.join(os.tmpdir(), "narada-drafts-"));
  const file = path.join(dir, "ses.md");
  fs.writeFileSync(file, "keep me\n");
  expect(() => captureRecipe({ dir, sessionId: "ses", body: "new" })).toThrow(/exists/);
  expect(fs.readFileSync(file, "utf8")).toBe("keep me\n");
});
