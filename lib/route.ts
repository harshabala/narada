import type { CapacityView } from "./capacity.ts";
import type { PlanSpec } from "./plans.ts";

const RANK = { light: 1, standard: 2, heavy: 3 } as const;

export interface RouteSuggestion {
  agent: string | null;
  reason: string;
  ranked: Array<{ agent: string; score: number }>;
  warnings: string[];
}

export function suggestRoute(input: {
  weight: "heavy" | "standard" | "light";
  capacity: CapacityView[];
  plans: Record<string, PlanSpec>;
  busyPaths: Array<{ agent: string; paths: string[] }>;
  paths: string[];
}): RouteSuggestion {
  const warnings: string[] = [];
  if (input.paths.length === 0) warnings.push("No file scope given; parallel safety relies on claims only");
  const need = RANK[input.weight];
  const eligible = Object.entries(input.plans).filter(([agent, spec]) => agent !== "codex" && RANK[spec.capability] >= need);
  if (input.weight === "heavy" && eligible.length === 1 && eligible[0]?.[0] === "claude-code") {
    warnings.push("heavy work: only claude-code is ranked heavy");
  }
  const ranked = eligible.flatMap(([agent]) => {
    const held = input.busyPaths.find((row) => row.agent === agent)?.paths ?? [];
    if (input.paths.some((file) => held.some((prefix) => file.startsWith(prefix)))) {
      warnings.push(`${agent} is skipped because it holds a matching path`);
      return [];
    }
    const reading = input.capacity.find((row) => row.agent === agent);
    const unknown = !reading || reading.source === "unknown" || reading.usedPct === null;
    const headroom = unknown || reading.usedPct === null ? 50 : 100 - reading.usedPct;
    const strengths = input.plans[agent]?.strengths.length ? 1 : 0;
    return [{ agent, score: headroom * 0.6 + strengths * 0.4 }];
  }).sort((a, b) => b.score - a.score || a.agent.localeCompare(b.agent));
  const unknown = input.capacity.some((row) => row.source === "unknown" || row.usedPct === null);
  const reason = [
    input.weight === "heavy" && eligible.length === 1 ? "heavy work: only claude-code is ranked heavy" : "",
    unknown ? "limits unknown" : "",
  ].filter(Boolean).join("; ");
  return { agent: ranked[0]?.agent ?? null, reason, ranked, warnings };
}
