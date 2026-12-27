import { describe, expect, test } from "bun:test";
import { createRecipeRun, listRecipeRuns, recipeSuccessStats, updateRecipeRun } from "./recipe-runs.ts";
import { Store } from "./store.ts";

describe("recipe_runs tracking (schema v6)", () => {
  test("creates, updates, lists runs, and counts only marker/report done in successRate", () => {
    const store = new Store(":memory:");
    try {
      const r1 = createRecipeRun(store, { recipe: "security-pass", project: "Narada", agent: "claude-code" });
      const r2 = createRecipeRun(store, { recipe: "security-pass", project: "Narada", agent: "grok" });
      const r3 = createRecipeRun(store, { recipe: "security-pass", project: "Narada", agent: "antigravity" });
      const r4 = createRecipeRun(store, { recipe: "design-polish-pass", project: "Narada", agent: "antigravity" });

      updateRecipeRun(store, r1.id, { match: "report", outcome: "done", tokens: 4200, checksPassed: "bun test" });
      updateRecipeRun(store, r2.id, { match: "marker", outcome: "declined", tokens: 1100 });
      // time-only matches must be excluded from successRate
      updateRecipeRun(store, r3.id, { match: "time", outcome: "done", tokens: 900 });

      const runs = listRecipeRuns(store, { project: "Narada" });
      expect(runs.length).toBe(4);

      const stats = recipeSuccessStats(runs);
      const sec = stats.find((s) => s.recipe === "security-pass")!;
      expect(sec.total).toBe(3);
      expect(sec.verifiedTotal).toBe(2);
      expect(sec.verifiedDone).toBe(1);
      expect(sec.successRate).toBeCloseTo(0.5, 6);

      const des = stats.find((s) => s.recipe === "design-polish-pass")!;
      expect(des.recipe).toBe("design-polish-pass");
      expect(des.verifiedTotal).toBe(0);
      expect(des.successRate).toBeNull(); // never fabricate 0%
      void r4;
    } finally {
      store.close();
    }
  });
});
