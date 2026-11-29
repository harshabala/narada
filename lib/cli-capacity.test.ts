import { describe, expect, test } from "bun:test";
import { formatCapacityLines } from "../cli.ts";

describe("narada capacity", () => {
  test("prints the agent, window, and source", () => {
    const text = formatCapacityLines([
      { agent: "claude-code", window: "5h", source: "live", usedPct: 42, stale: false, note: "" },
    ]);
    expect(text).toContain("claude-code");
    expect(text).toContain("5h");
    expect(text).toContain("live");
  });

  test("prints unknown, stale age, reset, plan, and best-for lines", () => {
    const now = Date.parse("2026-11-24T12:00:00Z");
    const text = formatCapacityLines(
      [
        {
          agent: "claude-code",
          window: "5h",
          source: "live",
          usedPct: 42,
          stale: false,
          note: "",
          plan: "pro",
          resetsAt: "2026-11-24T14:10:00Z",
          ageMinutes: 2,
        },
        {
          agent: "grok",
          window: "plan",
          source: "estimated",
          usedPct: null,
          stale: true,
          note: "Reading is stale",
          plan: "basic",
          ageMinutes: 42,
        },
        {
          agent: "antigravity",
          window: "plan",
          source: "unknown",
          usedPct: null,
          stale: true,
          note: "No reading yet",
          plan: "free",
        },
      ],
      { heavy: "claude-code", standard: "antigravity" },
      now,
    );
    expect(text).toContain("unknown");
    expect(text).toContain("stale, 42 min old");
    expect(text).toContain("resets in 2 h 10 m");
    expect(text).toContain("pro");
    expect(text).toContain("Best for heavy work now: claude-code");
    expect(text).toContain("Best for standard work now: antigravity");
    expect(text).toContain("estimated");
  });
});
