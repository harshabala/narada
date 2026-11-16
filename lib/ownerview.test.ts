import { expect, test } from "bun:test";
import * as fs from "node:fs";
import * as os from "node:os";
import * as path from "node:path";
import { postAssignment, pickUpAssignment, reportAssignment } from "./assignments.ts";
import { buildOwnerView } from "./ownerview.ts";
import { Store } from "./store.ts";

const row = (project: string, agent: any, withEdit = 1) => ({ agent, project, resolved: true, source: "git" as const, sessions: 2, coldSessions: 2, coldWithEdit: withEdit, medianFreshBeforeEdit: 100, medianTotalBeforeEdit: 1000, granularity: "call" as const, totalTokens: 5 });

test("owner view: tokens for this project only, brief size, assignments with results, last report per agent", () => {
  const h = fs.mkdtempSync(path.join(os.tmpdir(), "narada-ov-"));
  const s = new Store(path.join(h, "narada.db"));
  s.registerProject("Demo", path.join(h, "Demo"));
  const a = postAssignment(s, { project: "Demo", from: "Claude Code", to: "Codex", spec: { goal: "Add button" } });
  postAssignment(s, { project: "Demo", from: "Claude Code", to: "Grok", spec: { goal: "Write docs" } });
  pickUpAssignment(s, { project: "Demo", agent: "Codex", id: a.id });
  reportAssignment(s, { project: "Demo", agent: "Codex", id: a.id, outcome: "done", summary: "button added" });
  s.appendEvent({ project: "Demo", actor: "Grok", type: "progress", summary: "Read the docs" });
  s.appendEvent({ project: "Demo", actor: "Grok", type: "progress", summary: "Wrote half the docs" });

  const v = buildOwnerView(s, "Demo", { ready: true, rows: [row("demo", "codex"), row("other", "grok"), row("demo", "claude-code", 0)] });
  expect(v.tokens.rows.map((r) => r.agent)).toEqual(["Codex"]);
  expect(v.brief!.tokens).toBeGreaterThan(0);
  expect(v.brief!.budget).toBe(2000);
  expect(v.assignments.map((x) => [x.to, x.state, x.result])).toEqual([["Grok", "pending", ""], ["Codex", "done", "button added"]]);
  expect(v.lastReported.find((r) => r.agent === "Grok")!.summary).toBe("Wrote half the docs");
  expect(buildOwnerView(s, "Demo", { ready: false, rows: [] }).tokens).toEqual({ ready: false, rows: [] });
  s.close();
});
