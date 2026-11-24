import { expect, test } from "bun:test";
import * as fs from "node:fs";
import * as os from "node:os";
import * as path from "node:path";
import { BRIEF_BUDGET_TOKENS, buildBrief, estimateTokens, gatherBriefInputs, layoutNotes, type BriefInputs } from "./brief.ts";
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
  references: [],
};

test("fixed sections, in order", () => {
  const b = buildBrief(base);
  const heads = [...b.matchAll(/^## (.+)$/gm)].map((m) => m[1]);
  expect(heads).toEqual(["Purpose", "Layout map", "References", "How to build and test", "Decisions and why", "Dead ends", "In flight", "Open questions"]);
});

test("byte-stable: same inputs, same bytes; changed input, changed bytes", () => {
  expect(buildBrief({ ...base })).toBe(buildBrief(JSON.parse(JSON.stringify(base))));
  expect(buildBrief(base)).not.toBe(buildBrief({ ...base, inFlight: ["t_2 [open] other"] }));
});

test("prefix is byte-identical when only in-flight changes", () => {
  const a = buildBrief(base);
  const b = buildBrief({ ...base, inFlight: ["t_2 [open] other"] });
  const prefix = (s: string) => s.split("## In flight")[0];
  expect(prefix(a)).toBe(prefix(b));
  const id = (s: string, name: string) => s.match(new RegExp(`${name}: ([0-9a-f]{12})`))?.[1];
  expect(id(a, "prefix-id")).toBe(id(b, "prefix-id"));
  expect(id(a, "brief-id")).not.toBe(id(b, "brief-id"));
});

test("prefix-id changes when decisions change", () => {
  const a = buildBrief(base);
  const b = buildBrief({ ...base, decisions: ["Use something else"] });
  const id = (s: string) => s.match(/prefix-id: ([0-9a-f]{12})/)?.[1];
  expect(id(a)).not.toBe(id(b));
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

test("layout lines say what each area is for, only from the repo's own docs; open questions come from the plan", () => {
  const root = fs.mkdtempSync(path.join(os.tmpdir(), "narada-brief-layout-"));
  const home = fs.mkdtempSync(path.join(os.tmpdir(), "narada-brief-layout-home-"));
  for (const d of ["lib", "web", "misc", "docs/plans"]) fs.mkdirSync(path.join(root, d), { recursive: true });
  for (const f of ["lib/a.ts", "web/i.ts", "misc/x.txt", "cli.ts", "server.ts", "notes.txt"]) fs.writeFileSync(path.join(root, f), "x");
  fs.writeFileSync(path.join(root, "web/README.md"), "# The web client. Written in React.\n");
  fs.writeFileSync(path.join(root, "README.md"), "# T\n\n## Layout\n\n- `lib/` - shared logic used by every entry point. More text.\n- `cli.ts` / `server.ts` -- the two entry points\n| `misc/` | Scratch space |\n");
  fs.writeFileSync(path.join(root, "docs/plans/2026-north-star.md"), "# P\n\n## Needs the owner\n- Pick the real projects\n  to measure on.\n- Confirm the purpose.\n");
  const store = new Store(path.join(home, "narada.db"));
  store.registerProject("L", root);
  const inputs = gatherBriefInputs("L", store);
  expect(inputs.layout).toContain("lib/ (1 files): shared logic used by every entry point.");
  expect(inputs.layout).toContain("web/ (2 files): The web client.");
  expect(inputs.layout).toContain("misc/ (1 files): Scratch space");
  expect(inputs.layout).toContain("cli.ts, server.ts: the two entry points");
  expect(inputs.layout.join("\n")).not.toContain("notes.txt:"); // undocumented files are listed, never described
  expect(inputs.openQuestions).toEqual(["Pick the real projects to measure on.", "Confirm the purpose."]);
  expect(layoutNotes([null, "random text"]).size).toBe(0);
  const a = buildBrief(inputs);
  expect(buildBrief(gatherBriefInputs("L", store))).toBe(a);
  expect(estimateTokens(a)).toBeLessThanOrEqual(BRIEF_BUDGET_TOKENS);
  store.close();
});
