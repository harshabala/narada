// Historical recipe runs backed by the `recipe_runs` SQLite table (schema v6).
import { randomBytes } from "node:crypto";
import type { Store } from "./store.ts";

export type RecipeMatch = "marker" | "report" | "time" | "none";
export type RecipeOutcome = "done" | "declined" | "unfinished" | "unknown";

export interface RecipeRunRow {
  id: string;
  recipe: string;
  project: string;
  agent: string;
  assignment_id: string | null;
  started_ts: string;
  ended_ts: string | null;
  session_id: string | null;
  match: RecipeMatch;
  tokens: number | null;
  outcome: RecipeOutcome;
  checks_passed: string | null;
}

export interface RecipeStats {
  recipe: string;
  total: number;
  verifiedDone: number;
  verifiedTotal: number;
  /** null when verifiedTotal == 0 (never fabricate 0%) */
  successRate: number | null;
}

export function createRecipeRun(
  store: Store,
  opts: {
    recipe: string;
    project: string;
    agent: string;
    assignmentId?: string | null;
    sessionId?: string | null;
  },
): RecipeRunRow {
  const id = `rr_${randomBytes(4).toString("hex")}`;
  const ts = new Date(store.clock()).toISOString();
  const project = store.canonicalProject(opts.project);
  store.db
    .query(
      `INSERT INTO recipe_runs (id, recipe, project, agent, assignment_id, started_ts, ended_ts, session_id, match, tokens, outcome, checks_passed)
       VALUES (?, ?, ?, ?, ?, ?, NULL, ?, 'none', NULL, 'unknown', NULL)`,
    )
    .run(id, opts.recipe.trim(), project, opts.agent.trim(), opts.assignmentId ?? null, ts, opts.sessionId ?? null);
  return getRecipeRun(store, id)!;
}

export function getRecipeRun(store: Store, id: string): RecipeRunRow | null {
  return (store.db.query("SELECT * FROM recipe_runs WHERE id = ?").get(id) as RecipeRunRow | null) ?? null;
}

export function listRecipeRuns(
  store: Store,
  opts?: { project?: string; recipe?: string; limit?: number },
): RecipeRunRow[] {
  const where: string[] = [];
  const args: (string | number)[] = [];
  if (opts?.project) {
    where.push("project = ?");
    args.push(store.canonicalProject(opts.project));
  }
  if (opts?.recipe) {
    where.push("recipe = ?");
    args.push(opts.recipe);
  }
  const limit = Math.min(Math.max(Math.floor(opts?.limit ?? 100), 1), 500);
  args.push(limit);
  const clause = where.length ? `WHERE ${where.join(" AND ")}` : "";
  return store.db
    .query(`SELECT * FROM recipe_runs ${clause} ORDER BY started_ts DESC, id DESC LIMIT ?`)
    .all(...args) as RecipeRunRow[];
}

export function updateRecipeRun(
  store: Store,
  id: string,
  patch: {
    endedTs?: string | null;
    sessionId?: string | null;
    match?: RecipeMatch;
    tokens?: number | null;
    outcome?: RecipeOutcome;
    checksPassed?: string | null;
  },
): RecipeRunRow | null {
  const existing = getRecipeRun(store, id);
  if (!existing) return null;
  const endedTs = patch.endedTs !== undefined ? patch.endedTs : existing.ended_ts;
  const sessionId = patch.sessionId !== undefined ? patch.sessionId : existing.session_id;
  const match = patch.match ?? existing.match;
  const tokens = patch.tokens !== undefined ? patch.tokens : existing.tokens;
  const outcome = patch.outcome ?? existing.outcome;
  const checksPassed = patch.checksPassed !== undefined ? patch.checksPassed : existing.checks_passed;
  store.db
    .query(
      `UPDATE recipe_runs
       SET ended_ts = ?, session_id = ?, match = ?, tokens = ?, outcome = ?, checks_passed = ?
       WHERE id = ?`,
    )
    .run(endedTs, sessionId, match, tokens, outcome, checksPassed, id);
  return getRecipeRun(store, id);
}

/** Success rates count ONLY `outcome = 'done'` with `match` in ('marker', 'report'). */
export function recipeSuccessStats(runs: RecipeRunRow[]): RecipeStats[] {
  const map = new Map<string, { total: number; verifiedDone: number; verifiedTotal: number }>();
  for (const r of runs) {
    const cur = map.get(r.recipe) ?? { total: 0, verifiedDone: 0, verifiedTotal: 0 };
    cur.total += 1;
    if (r.match === "marker" || r.match === "report") {
      cur.verifiedTotal += 1;
      if (r.outcome === "done") cur.verifiedDone += 1;
    }
    map.set(r.recipe, cur);
  }
  return [...map.entries()]
    .map(([recipe, s]) => ({
      recipe,
      total: s.total,
      verifiedDone: s.verifiedDone,
      verifiedTotal: s.verifiedTotal,
      successRate: s.verifiedTotal > 0 ? s.verifiedDone / s.verifiedTotal : null,
    }))
    .sort((a, b) => a.recipe.localeCompare(b.recipe));
}
