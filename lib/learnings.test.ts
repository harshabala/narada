import { spawnSync } from "node:child_process";
import * as fs from "node:fs";
import * as os from "node:os";
import * as path from "node:path";
import { expect, test } from "bun:test";
import { getBrief } from "./brief.ts";
import { sessionEnd } from "./hooks.ts";
import { Store } from "./store.ts";

function git(dir: string, args: string[]): string {
  const env: NodeJS.ProcessEnv = {};
  for (const [k, v] of Object.entries(process.env)) {
    if (!k.startsWith("GIT_")) env[k] = v;
  }
  const res = spawnSync("git", args, { cwd: dir, env, encoding: "utf-8" });
  if (res.status !== 0) throw new Error(res.stderr || res.stdout);
  return res.stdout.trim();
}

test("a session with no Narada calls still puts its stated decision in the brief, and drops it when the file changes", () => {
  const root = fs.mkdtempSync(path.join(os.tmpdir(), "narada-learn-"));
  const home = fs.mkdtempSync(path.join(os.tmpdir(), "narada-learn-home-"));
  git(root, ["init"]);
  git(root, ["config", "user.name", "Test Agent"]);
  git(root, ["config", "user.email", "test@example.com"]);
  fs.writeFileSync(path.join(root, "README.md"), "# Demo\n");
  git(root, ["add", "README.md"]);
  git(root, ["commit", "--no-gpg-sign", "-m", "init"]);

  const store = new Store(path.join(home, "narada.db"));
  store.registerProject("Demo", root);
  git(root, ["config", "--local", "narada.project", "Demo"]);

  fs.mkdirSync(path.join(root, "lib"));
  fs.writeFileSync(path.join(root, "lib/auth.ts"), "export const bind = '127.0.0.1';\n");
  git(root, ["add", "lib/auth.ts"]);
  git(root, ["commit", "--no-gpg-sign", "-m", "fix: keep the token local\n\nDecision: keep the token on loopback, because the bus must not leave the machine."]);

  expect(store.listEvents({ project: "Demo", limit: 20 })).toEqual([]);

  const end = sessionEnd({ repo: root, agent: "Claude Code", store, env: {}, now: () => 1_700_000_060_000 });
  expect(end.ok).toBe(true);

  const brief = getBrief("Demo", store).brief;
  expect(brief).toContain("keep the token on loopback, because the bus must not leave the machine.");
  expect(brief).toContain("lib/auth.ts");

  fs.writeFileSync(path.join(root, "lib/auth.ts"), "export const bind = '0.0.0.0';\n");
  expect(getBrief("Demo", store).brief).not.toContain("keep the token on loopback");
  store.close();
});

test("a commit subject is not treated as a decision", () => {
  const root = fs.mkdtempSync(path.join(os.tmpdir(), "narada-learn-plain-"));
  const home = fs.mkdtempSync(path.join(os.tmpdir(), "narada-learn-plain-home-"));
  git(root, ["init"]);
  git(root, ["config", "user.name", "Test Agent"]);
  git(root, ["config", "user.email", "test@example.com"]);
  fs.writeFileSync(path.join(root, "README.md"), "# Demo\n");
  git(root, ["add", "README.md"]);
  git(root, ["commit", "--no-gpg-sign", "-m", "init"]);
  const store = new Store(path.join(home, "narada.db"));
  store.registerProject("Plain", root);
  git(root, ["config", "--local", "narada.project", "Plain"]);
  fs.writeFileSync(path.join(root, "lib.ts"), "export const n = 1;\n");
  git(root, ["add", "lib.ts"]);
  git(root, ["commit", "--no-gpg-sign", "-m", "feat: rename the helper"]);
  sessionEnd({ repo: root, agent: "Claude Code", store, env: {}, now: () => 1_700_000_060_000 });
  const brief = getBrief("Plain", store).brief;
  const decisions = brief.split("## Decisions and why\n")[1]?.split("\n## ")[0] ?? "";
  expect(decisions).not.toContain("rename the helper");
  store.close();
});

test("a session records a dead end, a gotcha, and the directories it wrote, and drops them when a tied file changes", () => {
  const root = fs.mkdtempSync(path.join(os.tmpdir(), "narada-learn-types-"));
  const home = fs.mkdtempSync(path.join(os.tmpdir(), "narada-learn-types-home-"));
  git(root, ["init"]);
  git(root, ["config", "user.name", "Test Agent"]);
  git(root, ["config", "user.email", "test@example.com"]);
  fs.writeFileSync(path.join(root, "README.md"), "# Demo\n");
  git(root, ["add", "README.md"]);
  git(root, ["commit", "--no-gpg-sign", "-m", "init"]);

  const store = new Store(path.join(home, "narada.db"));
  store.registerProject("Typed", root);
  git(root, ["config", "--local", "narada.project", "Typed"]);

  fs.mkdirSync(path.join(root, "lib"));
  fs.mkdirSync(path.join(root, "docs"));
  fs.writeFileSync(path.join(root, "lib/hook.ts"), "export const n = 1;\n");
  fs.writeFileSync(path.join(root, "docs/note.md"), "note\n");
  git(root, ["add", "lib/hook.ts", "docs/note.md"]);
  git(root, ["commit", "--no-gpg-sign", "-m", "fix: stop parsing transcripts\n\nDead end: transcript prose has no decision field.\nGotcha: the hook sees the commit only after it lands."]);

  sessionEnd({ repo: root, agent: "Claude Code", store, env: {}, now: () => 1_700_000_060_000 });
  const brief = getBrief("Typed", store).brief;
  const dead = brief.split("## Dead ends\n")[1]?.split("\n## ")[0] ?? "";
  const decisions = brief.split("## Decisions and why\n")[1]?.split("\n## ")[0] ?? "";
  const layout = brief.split("## Layout map\n")[1]?.split("\n## ")[0] ?? "";
  expect(dead).toContain("transcript prose has no decision field");
  expect(dead).toContain("Gotcha: the hook sees the commit only after it lands");
  expect(decisions).not.toContain("transcript prose");
  expect(layout).toContain("lib/");
  expect(layout).toContain("docs/");

  fs.writeFileSync(path.join(root, "lib/hook.ts"), "export const n = 2;\n");
  const after = getBrief("Typed", store).brief;
  expect(after).not.toContain("transcript prose has no decision field");
  expect(after).not.toContain("the hook sees the commit only after it lands");
  store.close();
});
