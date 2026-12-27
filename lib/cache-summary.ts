// Real prompt-cache & weekly activity summary computed from local session logs.
// Never invents ratios or zeroes out missing data: returns null ratio when no tokens were recorded.
import * as fs from "node:fs";
import * as os from "node:os";
import * as path from "node:path";
import type { SessionTokens, TokenAgent } from "./tokens.ts";

export interface DailyActivityBucket {
  /** YYYY-MM-DD (UTC) */
  day: string;
  sessions: number;
  cached: number;
  fresh: number;
  total: number;
}

export interface AgentCacheRow {
  agent: TokenAgent;
  sessions: number;
  cached: number;
  fresh: number;
  total: number;
  /** null when fresh + cached == 0 (never fabricate 0%) */
  hitRatio: number | null;
}

export interface CacheSummary {
  ready: boolean;
  project: string | null;
  windowDays: number;
  sessions: number;
  cached: number;
  fresh: number;
  total: number;
  hitRatio: number | null;
  byAgent: AgentCacheRow[];
  daily: DailyActivityBucket[];
}

export interface RecipeSummary {
  name: string;
  title: string;
  description: string;
  path: string;
  source: "user" | "repo";
}

export function buildCacheSummary(
  sessions: SessionTokens[],
  opts?: { project?: string | null; projectAliases?: string[]; windowDays?: number; nowMs?: number },
): CacheSummary {
  const windowDays = opts?.windowDays ?? 7;
  const nowMs = opts?.nowMs ?? Date.now();
  const cutoffMs = nowMs - windowDays * 24 * 60 * 60 * 1000;
  const names = new Set<string>();
  if (opts?.project) names.add(opts.project.toLowerCase());
  for (const a of opts?.projectAliases ?? []) {
    if (a) names.add(a.toLowerCase());
  }

  const filtered = sessions.filter((s) => {
    if (names.size > 0 && !names.has(s.project.toLowerCase())) return false;
    if (!s.startedAt) return false;
    const ms = Date.parse(s.startedAt);
    return Number.isFinite(ms) && ms >= cutoffMs && ms <= nowMs + 60_000;
  });

  const dayMap = new Map<string, DailyActivityBucket>();
  for (let i = windowDays - 1; i >= 0; i--) {
    const d = new Date(nowMs - i * 24 * 60 * 60 * 1000).toISOString().slice(0, 10);
    dayMap.set(d, { day: d, sessions: 0, cached: 0, fresh: 0, total: 0 });
  }

  const agentMap = new Map<TokenAgent, { sessions: number; cached: number; fresh: number; total: number }>();
  let totalCached = 0;
  let totalFresh = 0;
  let totalAll = 0;

  for (const s of filtered) {
    const cached = Math.max(0, s.usage.cached);
    const fresh = Math.max(0, s.usage.fresh);
    const total = Math.max(0, s.usage.total);
    totalCached += cached;
    totalFresh += fresh;
    totalAll += total;

    const bucket = agentMap.get(s.agent) ?? { sessions: 0, cached: 0, fresh: 0, total: 0 };
    bucket.sessions += 1;
    bucket.cached += cached;
    bucket.fresh += fresh;
    bucket.total += total;
    agentMap.set(s.agent, bucket);

    if (s.startedAt) {
      const dayKey = new Date(s.startedAt).toISOString().slice(0, 10);
      const day = dayMap.get(dayKey);
      if (day) {
        day.sessions += 1;
        day.cached += cached;
        day.fresh += fresh;
        day.total += total;
      }
    }
  }

  const denom = totalCached + totalFresh;
  const byAgent: AgentCacheRow[] = [...agentMap.entries()]
    .map(([agent, row]) => {
      const d = row.cached + row.fresh;
      return {
        agent,
        sessions: row.sessions,
        cached: row.cached,
        fresh: row.fresh,
        total: row.total,
        hitRatio: d > 0 ? row.cached / d : null,
      };
    })
    .sort((a, b) => a.agent.localeCompare(b.agent));

  return {
    ready: true,
    project: opts?.project ?? null,
    windowDays,
    sessions: filtered.length,
    cached: totalCached,
    fresh: totalFresh,
    total: totalAll,
    hitRatio: denom > 0 ? totalCached / denom : null,
    byAgent,
    daily: [...dayMap.values()],
  };
}

let cachedSessions: { at: number; sessions: SessionTokens[] } | null = null;
let cacheScanning = false;

/** Non-blocking worker cache for GET /api/usage/cache (mirrors tokenRowsNow). */
export function cacheSummaryNow(
  opts?: { project?: string | null; projectAliases?: string[]; windowDays?: number; nowMs?: number },
): CacheSummary {
  const now = opts?.nowMs ?? Date.now();
  const stale = !cachedSessions || now - cachedSessions.at > 60_000;
  if (stale && !cacheScanning) {
    cacheScanning = true;
    try {
      const w = new Worker(new URL("./cache.worker.ts", import.meta.url));
      w.onmessage = (e: MessageEvent) => {
        cachedSessions = { at: Date.now(), sessions: e.data as SessionTokens[] };
        cacheScanning = false;
        w.terminate();
      };
      w.onerror = () => {
        cacheScanning = false;
        w.terminate();
      };
    } catch {
      cacheScanning = false;
    }
  }
  if (!cachedSessions) {
    return {
      ready: false,
      project: opts?.project ?? null,
      windowDays: opts?.windowDays ?? 7,
      sessions: 0,
      cached: 0,
      fresh: 0,
      total: 0,
      hitRatio: null,
      byAgent: [],
      daily: [],
    };
  }
  return buildCacheSummary(cachedSessions.sessions, opts);
}

/** Scans user (~/.narada/recipes/*.md) and optional repo docs/recipes/*.md read-only. */
export function scanRecipes(repoRoot?: string | null, home: string = os.homedir()): RecipeSummary[] {
  const roots: Array<{ dir: string; source: "user" | "repo" }> = [
    { dir: path.join(home, ".narada", "recipes"), source: "user" },
  ];
  if (repoRoot) {
    roots.push({ dir: path.join(repoRoot, "docs", "recipes"), source: "repo" });
  }
  const seen = new Set<string>();
  const out: RecipeSummary[] = [];
  for (const { dir, source } of roots) {
    let entries: string[] = [];
    try {
      entries = fs.readdirSync(dir).filter((f) => f.endsWith(".md") && !f.startsWith(".")).sort();
    } catch {
      continue;
    }
    for (const file of entries) {
      const full = path.join(dir, file);
      let text = "";
      try {
        const st = fs.statSync(full);
        if (!st.isFile() || st.size > 128 * 1024) continue;
        text = fs.readFileSync(full, "utf8");
      } catch {
        continue;
      }
      const name = file.replace(/\.md$/, "");
      if (seen.has(`${source}:${name}`)) continue;
      seen.add(`${source}:${name}`);
      const titleMatch = /^#\s+(.+)$/m.exec(text);
      const descLine = text
        .split("\n")
        .map((l) => l.trim())
        .find((l) => l.length > 0 && !l.startsWith("#") && !l.startsWith("<!--") && !l.startsWith("---"));
      out.push({
        name,
        title: titleMatch?.[1]?.trim() || name,
        description: (descLine ?? "").slice(0, 200),
        path: full,
        source,
      });
    }
  }
  return out;
}
