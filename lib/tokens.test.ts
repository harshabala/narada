import { expect, test } from "bun:test";
import * as fs from "node:fs";
import * as os from "node:os";
import * as path from "node:path";
import { baseline, formatBaseline, parseAntigravitySession, parseClaudeSession, resolveProject, scanSessions, projectFromCwd } from "./tokens.ts";

// Synthetic fixtures that mimic the structure of each agent's files. No real transcript content.
const jl = (rows: unknown[]) => rows.map((r) => JSON.stringify(r)).join("\n") + "\n";
const w = (f: string, body: string) => (fs.mkdirSync(path.dirname(f), { recursive: true }), fs.writeFileSync(f, body));

function home(): string {
  const h = fs.mkdtempSync(path.join(os.tmpdir(), "narada-tokens-"));
  const sid = "11111111-1111-1111-1111-111111111111";
  const call = (id: string, ts: string, out: number, cr: number, content: unknown[], session = sid) => ({
    type: "assistant", sessionId: session, cwd: "/work/Demo", timestamp: ts,
    message: { id, model: "m", content, usage: { input_tokens: 2, cache_creation_input_tokens: 10, cache_read_input_tokens: cr, output_tokens: out } },
  });
  w(path.join(h, ".claude/projects/-work-Demo", `${sid}.jsonl`), jl([
    call("a", "2026-01-01T00:00:01Z", 5, 100, [{ type: "thinking" }]),
    call("a", "2026-01-01T00:00:01Z", 5, 100, [{ type: "text" }]), // same API response, repeated line
    call("b", "2026-01-01T00:00:02Z", 5, 200, [{ type: "tool_use", name: "Edit", input: { file_path: "/home/u/.claude/memory/x.md" } }]), // not a real edit
    call("c", "2026-01-01T00:00:03Z", 7, 300, [{ type: "tool_use", name: "Write", input: { file_path: "/work/Demo/a.ts" } }]),
    call("d", "2026-01-01T00:00:04Z", 1, 400, []),
  ]));
  w(path.join(h, ".claude/projects/-work-Demo", sid, "subagents", "agent-1.jsonl"), jl([
    call("s1", "2026-01-01T00:00:02.5Z", 3, 50, []), // before the edit
    call("s2", "2026-01-01T00:00:09Z", 3, 50, []), // after
  ]));
  w(path.join(h, ".codex/sessions/2026/01/01/rollout-x.jsonl"), jl([
    { type: "session_meta", payload: { id: "cx1", cwd: "/work/Demo", timestamp: "2026-01-01T00:00:00Z", parent_thread_id: null } },
    { type: "event_msg", payload: { type: "token_count", info: { total_token_usage: { input_tokens: 100, cached_input_tokens: 40, output_tokens: 10 } } } },
    { type: "response_item", payload: { type: "custom_tool_call", name: "apply_patch" } },
    { type: "event_msg", payload: { type: "token_count", info: { total_token_usage: { input_tokens: 300, cached_input_tokens: 200, output_tokens: 30 } } } },
    { type: "event_msg", payload: { type: "token_count", info: { total_token_usage: { input_tokens: 900, cached_input_tokens: 800, output_tokens: 90 } } } },
  ]));
  const g = path.join(h, ".grok/sessions/%2Fwork%2FDemo/g1");
  w(path.join(g, "summary.json"), JSON.stringify({ info: { id: "g1", cwd: "/work/Demo" }, created_at: "2026-01-01T00:00:00Z" }));
  w(path.join(g, "events.jsonl"), jl([
    { type: "turn_started", ts: "2026-01-01T00:00:00Z" },
    { type: "turn_started", ts: "2026-01-01T00:01:00Z" },
    { type: "tool_started", tool_name: "read_file", ts: "2026-01-01T00:00:10Z" },
    { type: "tool_started", tool_name: "search_replace", ts: "2026-01-01T00:01:10Z" },
    { type: "turn_started", ts: "2026-01-01T00:02:00Z" },
  ]));
  const tc = (total: number, cached: number, out: number) => ({ params: { update: { sessionUpdate: "turn_completed", usage: { totalTokens: total, cachedReadTokens: cached, outputTokens: out } } } });
  w(path.join(g, "updates.jsonl"), jl([tc(100, 50, 5), tc(200, 100, 10), tc(400, 300, 20)]));
  return h;
}

test("antigravity sums planner calls and counts only up to the first edit", () => {
  const transcript = [
    JSON.stringify({ type: "note", text: "redacted" }),
    JSON.stringify({ type: "PLANNER_RESPONSE", input_tokens: 100, cache_read_tokens: 1000, output_tokens: 10 }),
    JSON.stringify({ type: "PLANNER_RESPONSE", input_tokens: 200, cache_read_tokens: 0, output_tokens: 20, tool_calls: [{ name: "edit_file" }] }),
    JSON.stringify({ type: "PLANNER_RESPONSE", input_tokens: 300, cache_read_tokens: 0, output_tokens: 30 }),
  ].join("\n");
  const session = parseAntigravitySession(transcript, new Map([["conv-1", "/work/Demo"]]));
  expect(session?.agent).toBe("antigravity");
  expect(session?.usage.fresh).toBe(660);
  expect(session?.usage.cached).toBe(1000);
  expect(session?.beforeFirstEdit?.total).toBe(1330);
  expect(session?.granularity).toBe("call");
  expect(parseAntigravitySession(JSON.stringify({ type: "note" }), new Map())).toBeNull();
});

test("project name strips worktree suffix and case", () => {
  expect(projectFromCwd("/a/Narada/.claude/worktrees/x")).toBe("narada");
  expect(projectFromCwd("/a/B")).toBe("b");
});

test("claude: dedupes repeated lines, ignores memory-file edits, counts subagents before the edit", () => {
  const h = home();
  const s = parseClaudeSession(path.join(h, ".claude/projects/-work-Demo/11111111-1111-1111-1111-111111111111.jsonl"))!;
  const fresh = (out: number) => 2 + 10 + out;
  // a, b, c main calls + subagent s1 (before edit at c)
  expect(s.beforeFirstEdit!.fresh).toBe(fresh(5) + fresh(5) + fresh(7) + fresh(3));
  expect(s.beforeFirstEdit!.cached).toBe(100 + 200 + 300 + 50);
  expect(s.usage.fresh).toBe(fresh(5) + fresh(5) + fresh(7) + fresh(1) + fresh(3) + fresh(3));
  expect(s.project).toBe("demo");
});

test("scan and baseline across the three agents", () => {
  const rows = baseline(scanSessions(home()));
  const by = Object.fromEntries(rows.map((r) => [r.agent, r]));
  expect(by["codex"]!.medianTotalBeforeEdit).toBe(330);
  expect(by["codex"]!.medianFreshBeforeEdit).toBe(330 - 200);
  expect(by["grok"]!.medianTotalBeforeEdit).toBe(300); // turns 1 and 2
  expect(by["grok"]!.granularity).toBe("turn");
  expect(by["claude-code"]!.coldWithEdit).toBe(1);
});

test("project identity: worktrees fold into the main repo; missing folders are unresolved", () => {
  const root = fs.realpathSync(fs.mkdtempSync(path.join(os.tmpdir(), "narada-tokens-git-")));
  const repo = path.join(root, "My-Repo");
  const git = (cwd: string, ...a: string[]) => {
    const r = Bun.spawnSync(["git", "-C", cwd, "-c", "user.email=t@t", "-c", "user.name=t", ...a], { stdout: "pipe", stderr: "pipe" });
    expect(r.exitCode).toBe(0);
  };
  fs.mkdirSync(repo);
  git(repo, "init", "-q");
  git(repo, "commit", "-q", "--allow-empty", "-m", "init");
  const wt = path.join(root, "odd-worktree-name");
  git(repo, "worktree", "add", "-q", "-b", "feat", wt);
  fs.mkdirSync(path.join(repo, "sub"));
  expect(resolveProject(repo)).toEqual({ project: "my-repo", resolved: true, source: "git" });
  expect(resolveProject(path.join(repo, "sub"))).toEqual({ project: "my-repo", resolved: true, source: "git" });
  expect(resolveProject(wt)).toEqual({ project: "my-repo", resolved: true, source: "git" });
  const plain = path.join(root, "not-a-repo");
  fs.mkdirSync(plain);
  expect(resolveProject(plain)).toEqual({ project: "not-a-repo", resolved: false, source: "folder" });
  expect(resolveProject(path.join(root, "gone"))).toEqual({ project: "gone", resolved: false, source: "folder" });
});

test("alias map applies to gone folders only, never to a real git project, and shows as (alias)", () => {
  const h = home();
  const rows0 = baseline(scanSessions(h));
  expect(rows0.every((r) => r.source === "folder")).toBe(true);
  const rows = baseline(scanSessions(h, { demo: "Real-Project" }));
  expect(rows.every((r) => r.project === "real-project" && r.source === "alias")).toBe(true);
  expect(formatBaseline(rows)).toContain("real-project (alias)");
  expect(formatBaseline(rows0)).toContain("demo (unresolved)");
  // a live git repo ignores aliases
  const root = fs.realpathSync(fs.mkdtempSync(path.join(os.tmpdir(), "narada-tokens-alias-")));
  Bun.spawnSync(["git", "-C", root, "init", "-q"]);
  const name = path.basename(root).toLowerCase();
  expect(resolveProject(root, { [name]: "other" })).toEqual({ project: name, resolved: true, source: "git" });
});
