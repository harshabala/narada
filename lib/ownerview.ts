// Data for the Hub's per-project "Overview" screen, in plain language for someone who directs agents.
import { basename } from "node:path";
import { listAssignments, type Assignment } from "./assignments.ts";
import { getBrief } from "./brief.ts";
import type { BaselineRow } from "./tokens.ts";
import type { Store } from "./store.ts";

export interface OwnerView {
  project: string;
  tokens: { ready: boolean; rows: { agent: string; sessions: number; withEdit: number; fresh: number | null; total: number | null; exact: boolean }[] };
  brief: { tokens: number; budget: number } | null;
  assignments: { id: string; from: string; to: string; goal: string; state: string; result: string }[];
  lastReported: { agent: string; summary: string; ts: string }[];
}

const AGENT_LABEL: Record<string, string> = { "claude-code": "Claude Code", codex: "Codex", grok: "Grok", antigravity: "Antigravity" };

export function buildOwnerView(store: Store, project: string, tokens: { ready: boolean; rows: BaselineRow[] }): OwnerView {
  const names = new Set([project.toLowerCase()]);
  const root = store.getProject(project)?.rootPath;
  if (root) names.add(basename(root).toLowerCase());
  const mine = tokens.rows.filter((r) => names.has(r.project) && r.coldWithEdit > 0);

  let brief: OwnerView["brief"] = null;
  try {
    const b = getBrief(project, store);
    brief = { tokens: b.tokens, budget: b.budget };
  } catch {}

  const all = listAssignments(store, { project });
  const open = all.filter((a) => a.state === "pending" || a.state === "picked_up");
  const recent = all.filter((a) => !open.includes(a)).slice(-6).reverse();
  const pick = (a: Assignment) => ({ id: a.id, from: a.from, to: a.to, goal: a.spec.goal, state: a.state, result: a.result });

  const rows = store.db
    .query(
      `SELECT actor, summary, ts FROM events e WHERE project = ? AND type IN ('progress','done','handoff','blocked','needs_review')
         AND id = (SELECT MAX(id) FROM events WHERE project = e.project AND actor = e.actor AND type IN ('progress','done','handoff','blocked','needs_review'))
       ORDER BY id DESC LIMIT 8`,
    )
    .all(store.canonicalProject(project)) as { actor: string; summary: string; ts: string }[];

  return {
    project,
    tokens: {
      ready: tokens.ready,
      rows: mine.map((r) => ({
        agent: AGENT_LABEL[r.agent] ?? r.agent,
        sessions: r.coldSessions,
        withEdit: r.coldWithEdit,
        fresh: r.medianFreshBeforeEdit,
        total: r.medianTotalBeforeEdit,
        exact: r.granularity === "call",
      })),
    },
    brief,
    assignments: [...open.map(pick), ...recent.map(pick)],
    lastReported: rows.map((r) => ({ agent: r.actor, summary: r.summary.replace(/\s+/g, " ").slice(0, 200), ts: r.ts })),
  };
}
