import type { Store } from "./store.ts";

export interface CapacityView {
  agent: string;
  window: string;
  source: "live" | "estimated" | "unknown";
  usedPct: number | null;
  resetsAt: string | null;
  stale: boolean;
  ageMinutes: number | null;
  note: string;
  plan?: string;
}

type CapacityRow = CapacityView;

const AGENTS = ["claude-code", "grok", "antigravity"] as const;
const STALE_MS = 30 * 60 * 1000;
const MAX_BODY = 64 * 1024;

export function capacityRequest(store: Store, raw: string, now = Date.now()): { status: number; body: { ok?: boolean; error?: string } } {
  if (raw.length > MAX_BODY) return { status: 413, body: { error: "body too large" } };
  try {
    recordClaudeStatus(store, JSON.parse(raw), now);
  } catch {
    return { status: 400, body: { error: "invalid json" } };
  }
  return { status: 200, body: { ok: true } };
}

export function claudeStatuslineDetail(
  settingsText: string | null,
  scriptPath: string,
  claudeHomeExists = true,
): { ok: boolean; detail: string } {
  if (settingsText?.includes("narada-statusline")) {
    return { ok: true, detail: "statusLine command includes narada-statusline" };
  }
  // The status line is a Claude Code setting: with no ~/.claude there is nothing to paste it into.
  if (settingsText === null && !claudeHomeExists) {
    return { ok: true, detail: "Claude Code is not set up here (no ~/.claude); nothing to configure" };
  }
  return {
    ok: false,
    detail: `Paste this into ~/.claude/settings.json. Narada does not write that file. "statusLine": { "type": "command", "command": "bun ${scriptPath}" }`,
  };
}

export function recordClaudeStatus(store: Store, status: unknown, now = Date.now()): void {
  const limits = limitsOf(status);
  if (!limits) return;
  write(store, "5h", limits.five_hour, now);
  write(store, "7d", limits.seven_day, now);
}

export function getCapacity(store: Store, now = Date.now()): CapacityRow[] {
  const saved = store.db.query("SELECT agent, window, used_pct, resets_at, source, detail, updated_ts FROM capacity").all() as Array<{
    agent: string;
    window: string;
    used_pct: number | null;
    resets_at: string | null;
    source: "live" | "estimated";
    detail: string;
    updated_ts: string;
  }>;
  const byKey = new Map(saved.map((row) => [`${row.agent}:${row.window}`, row]));
  const rows: CapacityRow[] = [];
  for (const agent of AGENTS) {
    const windows = agent === "claude-code" ? ["5h", "7d"] : ["plan"];
    for (const window of windows) {
      const row = byKey.get(`${agent}:${window}`);
      if (!row) {
        rows.push({ agent, window, source: "unknown", usedPct: null, resetsAt: null, stale: true, ageMinutes: null, note: "No reading yet" });
        continue;
      }
      const updated = Date.parse(row.updated_ts);
      const resets = row.resets_at ? Date.parse(row.resets_at) : NaN;
      const stale = now - updated > STALE_MS || (Number.isFinite(resets) && now > resets);
      const missingPlan = row.detail.startsWith("Add your plan to ");
      rows.push({
        agent,
        window,
        source: missingPlan ? "unknown" : row.source,
        usedPct: stale || missingPlan ? null : row.used_pct,
        resetsAt: row.resets_at,
        stale: missingPlan ? true : stale,
        ageMinutes: Number.isFinite(updated) ? Math.floor((now - updated) / 60_000) : null,
        note: missingPlan ? row.detail : stale ? "Reading is stale" : "",
      });
    }
  }
  return rows;
}

function write(store: Store, window: string, reading: { used_percentage?: number; resets_at?: number } | undefined, now: number): void {
  if (!reading || typeof reading.used_percentage !== "number") return;
  const resets = typeof reading.resets_at === "number" ? new Date(reading.resets_at * 1000).toISOString() : null;
  store.db.query(`
    INSERT INTO capacity (agent, window, used_pct, resets_at, source, detail, updated_ts)
    VALUES ('claude-code', ?, ?, ?, 'live', '', ?)
    ON CONFLICT(agent, window) DO UPDATE SET
      used_pct = excluded.used_pct,
      resets_at = excluded.resets_at,
      source = 'live',
      updated_ts = excluded.updated_ts
  `).run(window, reading.used_percentage, resets, new Date(now).toISOString());
}

function limitsOf(status: unknown): { five_hour?: { used_percentage?: number; resets_at?: number }; seven_day?: { used_percentage?: number; resets_at?: number } } | null {
  if (!status || typeof status !== "object" || !("rate_limits" in status)) return null;
  const limits = (status as { rate_limits?: unknown }).rate_limits;
  if (!limits || typeof limits !== "object") return null;
  return limits as { five_hour?: { used_percentage?: number; resets_at?: number }; seven_day?: { used_percentage?: number; resets_at?: number } };
}
