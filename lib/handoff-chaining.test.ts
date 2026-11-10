import { afterEach, beforeEach, expect, test } from "bun:test";
import * as fs from "node:fs";
import * as os from "node:os";
import * as path from "node:path";
import { normalizeTargetAgent } from "../cli.ts";
import { Store } from "./store.ts";

const CLI = path.join(import.meta.dir, "..", "cli.ts");
let home: string;
let exportDir: string;
let root: string;
let env: Record<string, string>;

beforeEach(() => {
  home = fs.mkdtempSync(path.join(os.tmpdir(), "narada-handoff-home-"));
  exportDir = fs.mkdtempSync(path.join(os.tmpdir(), "narada-handoff-export-"));
  root = fs.mkdtempSync(path.join(os.tmpdir(), "narada-handoff-root-"));
  env = {
    ...(process.env as Record<string, string>),
    NARADA_HOME: home,
    NARADA_EXPORT_DIR: exportDir,
    NARADA_SKIP_VAULT_GIT: "1",
    NARADA_ALLOW_FAKE: "1",
  };
  delete env.NARADA_DB_PATH;
});

afterEach(() => {
  for (const d of [home, exportDir, root]) fs.rmSync(d, { recursive: true, force: true });
});

const cli = (args: string[], extra: Record<string, string> = {}) =>
  Bun.spawn(["bun", CLI, ...args], { env: { ...env, ...extra }, stdout: "pipe", stderr: "pipe" });

async function run(args: string[], extra: Record<string, string> = {}) {
  const p = cli(args, extra);
  const [out, err] = await Promise.all([new Response(p.stdout).text(), new Response(p.stderr).text()]);
  return { code: await p.exited, out, err };
}

test("narada handoff rejects invalid target agent with clear error message", async () => {
  await run(["init", "chainproj", "chaining test goal"]);
  const r = await run(["handoff", "chainproj", "unknown-robot"]);
  expect(r.code).toBe(1);
  expect(r.err).toContain('Invalid target agent "unknown-robot". Valid target agents: codex, claude, grok, agy');
});

test("narada handoff with positional agent records handoff and dispatches supervisor", async () => {
  await run(["init", "chainproj", "chaining test goal"]);
  await run(["task", "add", "chainproj", "implement agent chaining"]);

  const r = await run(["handoff", "chainproj", "fake", "--root", root]);
  expect(r.code).toBe(0);
  expect(r.out).toContain('✓ Handoff recorded. Dispatched fake on project "chainproj".');
  expect(r.out).toMatch(/chainproj: cycle task=t_\w+ ok: fake executor completed/);

  // Verify handoff was recorded in store
  const s = new Store(path.join(home, "narada.db"));
  const handoffEvents = s.listEvents({ project: "chainproj" }).filter((e) => e.type === "handoff");
  expect(handoffEvents.length).toBeGreaterThanOrEqual(1);
  s.close();

  // Verify handoff was recorded in markdown file
  const handoffMd = fs.readFileSync(path.join(exportDir, "My Projects", "chainproj", "02-Handoff.md"), "utf-8");
  expect(handoffMd).toMatch(/Handed off to fake/);
});

test("narada handoff with --to and --dispatch records handoff and dispatches supervisor", async () => {
  await run(["init", "chainproj", "chaining test goal"]);
  await run(["task", "add", "chainproj", "verify flag dispatch"]);

  const r = await run(["handoff", "chainproj", "--to", "fake", "--dispatch", "--root", root]);
  expect(r.code).toBe(0);
  expect(r.out).toContain('✓ Handoff recorded. Dispatched fake on project "chainproj".');
  expect(r.out).toMatch(/chainproj: cycle task=t_\w+ ok: fake executor completed/);
});

test("narada handoff with positional agent and --dispatch false records handoff without dispatching", async () => {
  await run(["init", "chainproj", "chaining test goal"]);

  const r = await run(["handoff", "chainproj", "codex", "--dispatch", "false"]);
  expect(r.code).toBe(0);
  expect(r.out).toContain('Handoff recorded for "chainproj".');
  expect(r.out).toContain("To: codex");
  expect(r.out).not.toContain("Dispatched");

  // Verify markdown updated with target agent
  const handoffMd = fs.readFileSync(path.join(exportDir, "My Projects", "chainproj", "02-Handoff.md"), "utf-8");
  expect(handoffMd).toMatch(/to_agent:\s*"Codex"/i);
});

test("narada handoff legacy --to <agent> without dispatch is backward compatible", async () => {
  await run(["init", "chainproj", "chaining test goal"]);

  const r = await run([
    "handoff",
    "chainproj",
    "--to",
    "ArbitraryCustomAgent",
    "--from",
    "LeadDev",
    "--summary",
    "Manual handover note",
    "--next-steps",
    "Verify compatibility",
  ]);
  expect(r.code).toBe(0);
  expect(r.out).toContain('Handoff recorded for "chainproj".');
  expect(r.out).toContain("To: ArbitraryCustomAgent");

  const handoffMd = fs.readFileSync(path.join(exportDir, "My Projects", "chainproj", "02-Handoff.md"), "utf-8");
  expect(handoffMd).toMatch(/to_agent:\s*"ArbitraryCustomAgent"/);
  expect(handoffMd).toContain("Manual handover note");
});

test("narada supervisor alias runs supervisor cycle identically to supervise", async () => {
  await run(["init", "chainproj", "chaining test goal"]);
  await run(["task", "add", "chainproj", "test supervisor alias"]);

  const r = await run(["supervisor", "chainproj", "--once", "--executor", "fake", "--root", root]);
  expect(r.code).toBe(0);
  expect(r.out).toMatch(/chainproj: cycle task=t_\w+ ok: fake executor completed: test supervisor alias/);
});

test("normalizeTargetAgent handles case-insensitivity, aliases, valid targets, and rejections", () => {
  // Case-insensitivity
  expect(normalizeTargetAgent("CODEX")).toBe("codex");
  expect(normalizeTargetAgent("Claude")).toBe("claude");
  expect(normalizeTargetAgent("GrOk")).toBe("grok");
  expect(normalizeTargetAgent("AGY")).toBe("agy");

  // Aliases
  expect(normalizeTargetAgent("openai-codex")).toBe("codex");
  expect(normalizeTargetAgent("OpenAI-Codex")).toBe("codex");
  expect(normalizeTargetAgent("claude code")).toBe("claude");
  expect(normalizeTargetAgent("Claude Code")).toBe("claude");
  expect(normalizeTargetAgent("claude-code")).toBe("claude");
  expect(normalizeTargetAgent("xai-grok")).toBe("grok");
  expect(normalizeTargetAgent("antigravity")).toBe("agy");
  expect(normalizeTargetAgent("Antigravity")).toBe("agy");

  // Valid canonical targets
  expect(normalizeTargetAgent("codex")).toBe("codex");
  expect(normalizeTargetAgent("claude")).toBe("claude");
  expect(normalizeTargetAgent("grok")).toBe("grok");
  expect(normalizeTargetAgent("agy")).toBe("agy");
  expect(normalizeTargetAgent("fake")).toBe("fake");

  // Rejection of invalid targets
  expect(normalizeTargetAgent("unknown-robot")).toBeNull();
  expect(normalizeTargetAgent("gpt-4")).toBeNull();
  expect(normalizeTargetAgent("")).toBeNull();
  expect(normalizeTargetAgent("   ")).toBeNull();
  expect(normalizeTargetAgent("custom-agent")).toBeNull();
});

test("narada handoff logs pre-dispatch message before supervisor runs", async () => {
  await run(["init", "chainproj", "chaining test goal"]);
  await run(["task", "add", "chainproj", "pre-dispatch log test"]);

  const r = await run(["handoff", "chainproj", "fake", "--root", root]);
  expect(r.code).toBe(0);
  expect(r.out).toContain("Handoff recorded. Dispatching fake...");
  expect(r.out).toContain('✓ Handoff recorded. Dispatched fake on project "chainproj".');
});
