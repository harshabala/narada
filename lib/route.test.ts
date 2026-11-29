import { expect, test } from "bun:test";
import { suggestRoute } from "./route.ts";
import type { CapacityView } from "./capacity.ts";
import type { PlanSpec } from "./plans.ts";

const plans: Record<string, PlanSpec> = {
  "claude-code": { plan: "pro", windowHours: 5, capability: "heavy", strengths: ["reasoning"] },
  grok: { plan: "basic", windowHours: 24, capability: "standard", strengths: ["implementation"] },
  antigravity: { plan: "free", windowHours: 24, capability: "standard", strengths: ["design polish"] },
  codex: { plan: "plus", windowHours: 24, capability: "heavy", strengths: ["implementation"] },
};

function row(agent: string, usedPct: number | null, source: CapacityView["source"] = "live"): CapacityView {
  return { agent, window: "plan", source, usedPct, resetsAt: null, stale: source === "unknown", ageMinutes: null, note: source === "unknown" ? "No reading yet" : "" };
}

test("a heavy task stays with the only heavy agent", () => {
  const result = suggestRoute({
    weight: "heavy",
    capacity: [row("claude-code", 90), row("antigravity", 10)],
    plans,
    busyPaths: [],
    paths: ["src/route.ts"],
  });
  expect(result.agent).toBe("claude-code");
  expect(result.reason).toContain("heavy work: only claude-code is ranked heavy");
  expect(result.ranked.some((item) => item.agent === "codex")).toBe(false);
});

test("a standard task prefers the agent with more headroom", () => {
  const result = suggestRoute({
    weight: "standard",
    capacity: [row("grok", 80), row("antigravity", 20)],
    plans,
    busyPaths: [],
    paths: ["src/route.ts"],
  });
  expect(result.ranked[0]?.agent).toBe("antigravity");
});

test("a held path skips that agent", () => {
  const result = suggestRoute({
    weight: "standard",
    capacity: [row("grok", 10), row("antigravity", 40)],
    plans,
    busyPaths: [{ agent: "grok", paths: ["src/ui/"] }],
    paths: ["src/ui/x.ts"],
  });
  expect(result.ranked.some((item) => item.agent === "grok")).toBe(false);
  expect(result.warnings.some((warning) => warning.includes("grok"))).toBe(true);
});

test("unknown limits still route by strengths", () => {
  const result = suggestRoute({
    weight: "light",
    capacity: [row("claude-code", null, "unknown"), row("grok", null, "unknown"), row("antigravity", null, "unknown")],
    plans,
    busyPaths: [],
    paths: [],
  });
  expect(result.agent).not.toBeNull();
  expect(result.reason).toContain("limits unknown");
  expect(result.warnings).toContain("No file scope given; parallel safety relies on claims only");
});
