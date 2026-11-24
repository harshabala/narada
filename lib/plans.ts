import * as fs from "node:fs";
import type { Store } from "./store.ts";

export interface PlanSpec {
  plan: string;
  windowHours: number;
  allowanceTokens?: number;
  capability: "heavy" | "standard" | "light";
  strengths: string[];
}

const PLAN_NOTE = "Add your plan to ~/.narada/plans.toml";

export function readPlans(file = `${process.env.HOME}/.narada/plans.toml`): Record<string, PlanSpec> {
  let text: string;
  try {
    text = fs.readFileSync(file, "utf8");
  } catch {
    return {};
  }
  try {
    return parsePlans(text);
  } catch {
    return {};
  }
}

export function refreshEstimates(
  store: Store,
  plans: Record<string, PlanSpec>,
  sessions: Array<{ agent: string; startedAt: string; usage?: { total?: number } }>,
  now: number,
): void {
  for (const agent of ["grok", "antigravity"] as const) {
    const spec = plans[agent];
    if (!spec?.allowanceTokens) {
      store.db.query(`
        INSERT INTO capacity (agent, window, used_pct, resets_at, source, detail, updated_ts)
        VALUES (?1, 'plan', NULL, NULL, 'estimated', ?2, ?3)
        ON CONFLICT(agent, window) DO UPDATE SET
          used_pct = NULL, resets_at = NULL, source = 'estimated', detail = ?2, updated_ts = ?3
      `).run(agent, PLAN_NOTE, new Date(now).toISOString());
      continue;
    }
    const windowMs = spec.windowHours * 60 * 60 * 1000;
    const inWindow = sessions.filter((session) => session.agent === agent && now - Date.parse(session.startedAt) <= windowMs);
    const total = inWindow.reduce((sum, session) => sum + (session.usage?.total ?? 0), 0);
    const oldest = inWindow.reduce((min, session) => Math.min(min, Date.parse(session.startedAt)), now);
    const used = Math.min(100, (total / spec.allowanceTokens) * 100);
    store.db.query(`
      INSERT INTO capacity (agent, window, used_pct, resets_at, source, detail, updated_ts)
      VALUES (?1, 'plan', ?2, ?3, 'estimated', '', ?4)
      ON CONFLICT(agent, window) DO UPDATE SET
        used_pct = ?2, resets_at = ?3, source = 'estimated', detail = '', updated_ts = ?4
    `).run(agent, used, new Date(oldest + windowMs).toISOString(), new Date(now).toISOString());
  }
}

function parsePlans(text: string): Record<string, PlanSpec> {
  const plans: Record<string, PlanSpec> = {};
  let current: string | null = null;
  for (const raw of text.split("\n")) {
    const line = raw.trim();
    const header = line.match(/^\[([a-z0-9-]+)\]$/);
    if (header) {
      current = header[1];
      plans[current] = { plan: "", windowHours: 24, capability: "standard", strengths: [] };
      continue;
    }
    if (!current || !line || line.startsWith("#")) continue;
    const match = line.match(/^([A-Za-z0-9_]+)\s*=\s*(.+)$/);
    if (!match) throw new Error("malformed");
    const spec = plans[current];
    const value = match[2].trim().replace(/^"|"$/g, "");
    if (match[1] === "plan") spec.plan = value;
    if (match[1] === "windowHours") spec.windowHours = Number(value);
    if (match[1] === "allowanceTokens") spec.allowanceTokens = Number(value);
    if (match[1] === "capability" && (value === "heavy" || value === "standard" || value === "light")) spec.capability = value;
    if (match[1] === "strengths") spec.strengths = value.replace(/^\[|\]$/g, "").split(",").map((item) => item.trim().replace(/^"|"/g, "")).filter(Boolean);
  }
  return plans;
}
