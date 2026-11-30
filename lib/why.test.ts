import { expect, test } from "bun:test";
import { execFileSync } from "node:child_process";
import * as fs from "node:fs";
import * as os from "node:os";
import * as path from "node:path";
import { buildStory } from "./why.ts";

function git(cwd: string, args: string[]): void {
  execFileSync("git", args, { cwd, stdio: "ignore" });
}

function repo(): string {
  const dir = fs.mkdtempSync(path.join(os.tmpdir(), "narada-why-"));
  git(dir, ["init", "-b", "main"]);
  git(dir, ["config", "user.email", "test@example.com"]);
  git(dir, ["config", "user.name", "Test"]);
  fs.writeFileSync(path.join(dir, "note.txt"), "one\n");
  git(dir, ["add", "note.txt"]);
  git(dir, ["commit", "-m", "first", "-m", "Agent-Session: claude:abc"]);
  fs.writeFileSync(path.join(dir, "note.txt"), "two\n");
  git(dir, ["add", "note.txt"]);
  git(dir, ["commit", "-m", "second", "-m", "Agent-Session: grok:def"]);
  return dir;
}

test("a file with two trailers lists both sessions oldest first", () => {
  const root = repo();
  const story = buildStory(null, { root, target: "note.txt", env: { PATH: "/nonexistent" } });
  expect(story.commits.map((commit) => commit.sessions[0]?.id)).toEqual(["abc", "def"]);
  expect(story.sessions.map((session) => session.agent)).toEqual(["claude", "grok"]);
});

test("a file with no trailer and no AgentsView names the gap", () => {
  const root = fs.mkdtempSync(path.join(os.tmpdir(), "narada-why-"));
  git(root, ["init", "-b", "main"]);
  git(root, ["config", "user.email", "test@example.com"]);
  git(root, ["config", "user.name", "Test"]);
  fs.writeFileSync(path.join(root, "plain.txt"), "plain\n");
  git(root, ["add", "plain.txt"]);
  git(root, ["commit", "-m", "plain"]);
  const story = buildStory(null, { root, target: "plain.txt", env: { PATH: "/nonexistent" } });
  expect(story.gaps.join(" ")).toContain("No agent session found");
});
