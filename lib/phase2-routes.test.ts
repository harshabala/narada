import { describe, expect, test } from "bun:test";
import * as fs from "node:fs";
import * as os from "node:os";
import * as path from "node:path";
import { buildCacheSummary, scanRecipes } from "./cache-summary.ts";
import { Store } from "./store.ts";
import { listAssignments, listRoster, postAssignment, updateRoster } from "./assignments.ts";
import { activeLearnings } from "./learnings.ts";
import { getBrief } from "./brief.ts";
import { suggestRoute } from "./route.ts";
import type { SessionTokens } from "./tokens.ts";

describe("Phase 2 backend helpers", () => {
  test("buildCacheSummary returns null ratio when no tokens exist (never fabricates 0%)", () => {
    const now = Date.parse("2026-12-26T12:00:00Z");
    const empty = buildCacheSummary([], { project: "Narada", nowMs: now });
    expect(empty.ready).toBe(true);
    expect(empty.sessions).toBe(0);
    expect(empty.hitRatio).toBeNull();
    expect(empty.daily.length).toBe(7);

    const sessions: SessionTokens[] = [
      {
        agent: "claude-code",
        project: "narada",
        resolved: true,
        source: "git",
        sessionId: "c1",
        startedAt: "2026-12-26T10:00:00Z",
        usage: { total: 1000, fresh: 200, cached: 800, output: 50 },
        beforeFirstEdit: null,
        granularity: "call",
        coldStart: true,
      },
      {
        agent: "grok",
        project: "narada",
        resolved: true,
        source: "git",
        sessionId: "g1",
        startedAt: "2026-12-25T10:00:00Z",
        usage: { total: 500, fresh: 500, cached: 0, output: 100 },
        beforeFirstEdit: null,
        granularity: "turn",
        coldStart: true,
      },
    ];
    const sum = buildCacheSummary(sessions, { project: "Narada", nowMs: now });
    expect(sum.sessions).toBe(2);
    expect(sum.cached).toBe(800);
    expect(sum.fresh).toBe(700);
    expect(sum.hitRatio).toBeCloseTo(800 / 1500, 6);
    expect(sum.byAgent.length).toBe(2);
    expect(sum.daily[6]!.sessions).toBe(1);
    expect(sum.daily[5]!.sessions).toBe(1);
  });

  test("scanRecipes reads user and repo markdown recipes safely", () => {
    const tmp = fs.mkdtempSync(path.join(os.tmpdir(), "narada-recipes-"));
    try {
      const home = path.join(tmp, "home");
      const repo = path.join(tmp, "repo");
      fs.mkdirSync(path.join(home, ".narada", "recipes"), { recursive: true });
      fs.mkdirSync(path.join(repo, "docs", "recipes"), { recursive: true });
      fs.writeFileSync(
        path.join(home, ".narada", "recipes", "fix-bug.md"),
        "# Fix Bug Recipe\nReproduce, patch, verify.\n",
      );
      fs.writeFileSync(
        path.join(repo, "docs", "recipes", "release.md"),
        "# Release Check\nRun tests and build.\n",
      );
      const recipes = scanRecipes(repo, home);
      expect(recipes.length).toBe(2);
      expect(recipes.map((r) => r.name).sort()).toEqual(["fix-bug", "release"]);
      expect(recipes.find((r) => r.name === "fix-bug")?.title).toBe("Fix Bug Recipe");
    } finally {
      fs.rmSync(tmp, { recursive: true, force: true });
    }
  });

  test("claim heartbeat and releaseClaim work for Unlock / Extend timer", () => {
    const store = new Store(":memory:");
    try {
      const taskId = store.createTask("Narada", "Wire backend");
      const claim = store.claimTask({ project: "Narada", taskId, agent: "grok", ttlSeconds: 60 });
      const extended = store.heartbeat(claim.claimId, 120);
      expect(Date.parse(extended.expiresAt)).toBeGreaterThan(Date.now() + 60_000);
      const active = store.listActiveClaims();
      expect(active.some((c) => c.claimId === claim.claimId)).toBe(true);
      store.releaseClaim(claim.claimId, { done: false, actor: "human" });
      expect(store.listTasks("Narada")[0]!.status).toBe("open");
    } finally {
      store.close();
    }
  });

  test("roster, assignments, learnings, brief, and codex-free routing work", () => {
    const store = new Store(":memory:");
    try {
      const roster = listRoster(store);
      expect(roster.length).toBeGreaterThanOrEqual(3);
      const updated = updateRoster(store, { name: "Grok", tier: "cheap", suitedTo: "fast edits" });
      expect(updated.tier).toBe("cheap");

      const a = postAssignment(store, {
        project: "Narada",
        from: "Claude Code",
        to: "Grok",
        spec: { goal: "Update hook live" },
      });
      expect(listAssignments(store, { project: "Narada" }).some((x) => x.id === a.id)).toBe(true);

      const brief = getBrief("Narada", store);
      expect(brief.prefixId.length).toBe(12);
      expect(brief.briefId.length).toBe(12);
      expect(brief.tokens).toBeGreaterThan(0);

      expect(activeLearnings(store, "Narada", os.tmpdir())).toEqual([]);

      const route = suggestRoute({
        weight: "standard",
        capacity: [
          { agent: "claude-code", plan: "pro", source: "reported", usedPct: 60, resetsAt: null, ageMinutes: 1, stale: false, label: null, status: "ok" } as any,
          { agent: "grok", plan: "basic", source: "reported", usedPct: 10, resetsAt: null, ageMinutes: 1, stale: false, label: null, status: "ok" } as any,
        ],
        plans: {
          "claude-code": { capability: "heavy", strengths: ["architecture"], plan: "pro" } as any,
          grok: { capability: "standard", strengths: ["speed"], plan: "basic" } as any,
          codex: { capability: "heavy", strengths: ["code"], plan: "plus" } as any,
        },
        busyPaths: [],
        paths: ["cli-commands/hook.ts"],
      });
      expect(route.agent).toBe("grok");
      expect(route.ranked.some((r) => r.agent === "codex")).toBe(false);
    } finally {
      store.close();
    }
  });
});
