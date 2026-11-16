import { expect, test } from "bun:test";
import * as fs from "node:fs";
import * as os from "node:os";
import * as path from "node:path";
import { BRIEF_BUDGET_TOKENS, buildBrief, estimateTokens, gatherBriefInputs, type BriefInputs } from "./brief.ts";
import { Store } from "./store.ts";

const base: BriefInputs = {
  project: "Demo",
  purpose: "A demo project.",
  layout: ["lib/ (3 files)"],
  build: ["bun run test: bun test"],
  decisions: ["Use Bun -- fast"],
  deadEnds: [],
  inFlight: ["t_1 [open] write tests"],
  openQuestions: [],
};

test("fixed sections, in order", () => {
  const b = buildBrief(base);
  const heads = [...b.matchAll(/^## (.+)$/gm)].map((m) => m[1]);
  expect(heads).toEqual(["Purpose", "Layout map", "How to build and test", "Decisions and why", "Dead ends", "In flight", "Open questions"]);
});

test("byte-stable: same inputs, same bytes; changed input, changed bytes", () => {
  expect(buildBrief({ ...base })).toBe(buildBrief(JSON.parse(JSON.stringify(base))));
  expect(buildBrief(base)).not.toBe(buildBrief({ ...base, inFlight: ["t_2 [open] other"] }));
});

test("hard budget: huge inputs still fit, and the budget is enforced", () => {
  const big = (n: number, w: string) => Array.from({ length: n }, (_, i) => `${w} item ${i} ${"lorem ipsum dolor sit amet ".repeat(12)}`);
  const huge: BriefInputs = { ...base, purpose: big(50, "p").join("\n"), layout: big(500, "l"), build: big(200, "b"), decisions: big(300, "d"), deadEnds: big(300, "x"), inFlight: big(300, "f"), openQuestions: big(300, "q") };
  const b = buildBrief(huge);
  expect(estimateTokens(b)).toBeLessThanOrEqual(BRIEF_BUDGET_TOKENS);
  expect(buildBrief(huge, 600).length).toBeLessThan(b.length);
  expect(estimateTokens(buildBrief(huge, 600))).toBeLessThanOrEqual(600);
  expect(() => buildBrief(huge, 20)).toThrow();
});

test("gathered from a real temp repo, stable across calls, changes when the repo changes", () => {
  const root = fs.mkdtempSync(path.join(os.tmpdir(), "narada-brief-repo-"));
  const home = fs.mkdtempSync(path.join(os.tmpdir(), "narada-brief-home-"));
  fs.mkdirSync(path.join(root, "lib"));
  fs.mkdirSync(path.join(root, "docs/decisions"), { recursive: true });
  fs.writeFileSync(path.join(root, "lib/a.ts"), "x");
  fs.writeFileSync(path.join(root, "package.json"), JSON.stringify({ scripts: { test: "bun test" } }));
  fs.writeFileSync(path.join(root, "bun.lock"), "");
  fs.writeFileSync(path.join(root, "PRODUCT.md"), "# P\n\n## Product Purpose\nShared memory for agents.\n");
  fs.writeFileSync(path.join(root, "docs/decisions/d1.md"), "# Decision: Use SQLite\n\n**Status:** accepted\n\n## Why\nOne local file.\n");
  const store = new Store(path.join(home, "narada.db"));
  store.registerProject("Demo", root);
  store.createTask("Demo", "first task");
  const a = buildBrief(gatherBriefInputs("Demo", store));
  const b = buildBrief(gatherBriefInputs("Demo", store));
  expect(a).toBe(b);
  expect(a).toContain("Shared memory for agents.");
  expect(a).toContain("Use SQLite -- One local file.");
  expect(a).toContain("bun run test: bun test");
  expect(a).toContain("lib/ (1 files)");
  fs.writeFileSync(path.join(root, "lib/b.ts"), "y");
  expect(buildBrief(gatherBriefInputs("Demo", store))).not.toBe(a);
  store.close();
});
