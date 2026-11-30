import * as fs from "node:fs";
import * as path from "node:path";
import type { Store } from "./store.ts";

export interface SettledRun {
  id: string;
  match: "report" | "marker" | "time" | "none";
  outcome: "done" | "declined" | "unfinished" | "unknown";
}

export function settleRuns(
  store: Store,
  now: number,
  evidence: {
    reports?: Array<{ assignmentId: string; outcome: "done" | "declined" | "unfinished" | "unknown" }>;
    sessions?: Array<{ project: string; agent: string; startedAt: string; marker: string | null }>;
  } = {},
): SettledRun[] {
  const runs = store.db.query("SELECT id, project, agent, assignment_id, started_ts FROM recipe_runs").all() as Array<{
    id: string;
    project: string;
    agent: string;
    assignment_id: string | null;
    started_ts: string;
  }>;
  const settled = runs.map((run) => settleOne(run, now, evidence));
  for (const row of settled) {
    store.db.query("UPDATE recipe_runs SET match = ?2, outcome = ?3, ended_ts = ?4 WHERE id = ?1").run(
      row.id,
      row.match,
      row.outcome,
      new Date(now).toISOString(),
    );
  }
  return settled;
}

export function successRate(rows: Array<{ match: string; outcome: string }>): number {
  if (rows.length === 0) return 0;
  const counted = rows.filter((row) => row.outcome === "done" && (row.match === "marker" || row.match === "report"));
  return counted.length / rows.length;
}

export function captureRecipe(input: { dir: string; sessionId: string; body: string }): void {
  const file = path.join(input.dir, `${input.sessionId}.md`);
  if (fs.existsSync(file)) throw new Error("draft already exists");
  fs.mkdirSync(input.dir, { recursive: true });
  fs.writeFileSync(file, input.body);
}

function settleOne(
  run: { id: string; project: string; agent: string; assignment_id: string | null; started_ts: string },
  now: number,
  evidence: {
    reports?: Array<{ assignmentId: string; outcome: "done" | "declined" | "unfinished" | "unknown" }>;
    sessions?: Array<{ project: string; agent: string; startedAt: string; marker: string | null }>;
  },
): SettledRun {
  const report = evidence.reports?.find((item) => item.assignmentId === run.assignment_id);
  if (report) return { id: run.id, match: "report", outcome: report.outcome };
  if (evidence.sessions?.some((session) => session.marker?.includes(run.id))) {
    return { id: run.id, match: "marker", outcome: "done" };
  }
  const started = Date.parse(run.started_ts);
  const day = 24 * 60 * 60 * 1000;
  if (now - started >= day) {
    const timed = evidence.sessions?.some((session) => {
      const at = Date.parse(session.startedAt);
      return session.project === run.project && session.agent === run.agent && at >= started && at - started <= 2 * 60 * 60 * 1000;
    });
    if (timed) return { id: run.id, match: "time", outcome: "unknown" };
    return { id: run.id, match: "none", outcome: "unfinished" };
  }
  return { id: run.id, match: "none", outcome: "unknown" };
}
