import { expect, test } from "bun:test";
import { PACKET_MAX_LINES, buildPacket } from "./packet.ts";
import type { EventRow, IssueRow, TaskRow } from "./store.ts";

const ev = (id: number, type: EventRow["type"], summary: string, payload: unknown = {}): EventRow => ({
  id,
  ts: `2026-01-01T00:00:${String(id % 60).padStart(2, "0")}.000Z`,
  project: "demo",
  actor: "agent",
  type,
  summary,
  payload,
  clientEventId: null,
});
const task: TaskRow = { id: "t_1", project: "demo", title: "Fix the parser", status: "claimed", claimOwner: "x", claimUntil: null };
const issue: IssueRow = { id: 1, project: "demo", severity: "warn", status: "open", title: "Flaky test", evidence: null, ts: "" };
const goal = { description: "Parser handles all fixtures", check: "bun test" };

test("packet snapshot", () => {
  const events = [
    ev(1, "goal_check", "goal check failed", { passed: false, tail: "1 fail" }),
    ev(2, "goal_check", "goal check passed", { passed: true, tail: "10 pass" }),
    ev(3, "progress", "refactored lexer"),
  ];
  expect(buildPacket({ project: "demo", goal, events, tasks: [task], issues: [issue] })).toMatchSnapshot();
});

test("caps at 80 lines with 500 events and reports the omitted count", () => {
  const events = Array.from({ length: 500 }, (_, i) => ev(i + 1, "progress", `step ${i + 1}\nwith newline`));
  const out = buildPacket({ project: "demo", goal, events, tasks: [task], issues: [issue] });
  const lines = out.split("\n");
  expect(lines.length).toBeLessThanOrEqual(PACKET_MAX_LINES);
  expect(lines.at(-1)).toMatch(/^\(\d+ older events omitted/);
  const shown = lines.filter((l) => l.startsWith("- #")).length;
  expect(Number(lines.at(-1)!.match(/\d+/)![0])).toBe(500 - shown);
  expect(out).toContain("#500 progress");
  expect(out).not.toContain("#1 progress");
});

test("deterministic, all six sections in order", () => {
  const args = { project: "demo", goal, events: [ev(1, "progress", "a")], tasks: [task], issues: [] };
  expect(buildPacket(args)).toBe(buildPacket(args));
  const heads = buildPacket(args).split("\n").filter((l) => l.startsWith("## "));
  expect(heads).toEqual(["## Goal", "## Core", "## Verified", "## Open", "## Next", "## Evidence"]);
});
