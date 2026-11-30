import { afterAll, beforeEach, describe, expect, test } from "bun:test";
import * as fs from "node:fs";
import * as os from "node:os";
import * as path from "node:path";

const home = fs.mkdtempSync(path.join(os.tmpdir(), "narada-tools-home-"));
process.env.NARADA_HOME = home;
process.env.NARADA_DB_PATH = path.join(home, "narada.db");
process.env.OBSIDIAN_VAULT_PATH = fs.mkdtempSync(path.join(os.tmpdir(), "narada-tools-vault-"));
process.env.NARADA_SKIP_VAULT_GIT = "1";

const { callTool, listTools, TOOLS } = await import("./tools.ts");
const { openStore } = await import("./store.ts");
const { initProject, DEFAULT_VAULT_PATH } = await import("./vault.ts");
if (!DEFAULT_VAULT_PATH.startsWith(os.tmpdir()) && !DEFAULT_VAULT_PATH.startsWith(fs.realpathSync(os.tmpdir()))) {
  throw new Error(`refusing to run against a non-temp vault: ${DEFAULT_VAULT_PATH} (export OBSIDIAN_VAULT_PATH=$(mktemp -d))`);
}
afterAll(() => {
  delete process.env.NARADA_SKIP_VAULT_GIT;
});

const store = openStore();
const call = (name: string, args: unknown, transport: "stdio" | "http" = "stdio") => callTool(name, args, { store, transport });
const ok = (name: string, args: unknown) => {
  const r = call(name, args);
  if (r.isError) throw new Error(`${name}: ${r.content[0]!.text}`);
  return r.structuredContent as any;
};
const text = (r: { content: { text: string }[] }) => r.content[0]!.text;

let n = 0;
let P: string;
let seed: number;
const events = (args: object) => ok("narada_get_events", { project: P, since_id: seed, ...args });
beforeEach(() => {
  P = `proj-${++n}`;
  initProject({ projectName: P, goal: "test" });
  seed = store.maxEventId();
});

describe("tool catalogue", () => {
  test("fixed order: narada_* first, then deprecated aliases", () => {
    expect(TOOLS.map((t) => t.name)).toEqual([
      "narada_status", "narada_route", "narada_recipe_list", "narada_why", "narada_get_context", "narada_get_reference", "narada_get_handoff", "narada_get_events", "narada_list_tasks",
      "narada_create_task", "narada_claim", "narada_heartbeat", "narada_unclaim", "narada_post_event",
      "narada_open_issue", "narada_write_handoff", "narada_search", "narada_snapshot",
      "narada_list_roster", "narada_update_roster", "narada_post_assignment", "narada_list_assignments",
      "narada_pick_up_assignment", "narada_report_assignment",
      "list_projects", "init_project", "get_project_context", "log_progress", "create_handoff",
      "get_latest_handoff", "archive_project", "adopt_project", "search_vault", "add_snapshot",
    ]);
  });

  test("names are spec-valid, schemas are objects, legacy is marked deprecated", () => {
    for (const t of TOOLS) {
      expect(t.name).toMatch(/^[A-Za-z0-9_.-]{1,128}$/);
      expect((t.inputSchema as any).type).toBe("object");
      expect(t.annotations).toBeDefined();
      expect(t.description.toLowerCase()).not.toContain("obsidian");
      if (t.name.startsWith("narada_")) expect(t.outputSchema).toBeDefined();
      else expect(t.description).toContain("[deprecated: use narada_*]");
    }
  });

  test("read tools are annotated read-only, writes are not", () => {
    const by = (n: string) => TOOLS.find((t) => t.name === n)!.annotations;
    expect(by("narada_status").readOnlyHint).toBe(true);
    expect(by("narada_get_events").readOnlyHint).toBe(true);
    expect(by("narada_post_event").readOnlyHint).toBe(false);
    expect(by("narada_claim").idempotentHint).toBe(true);
  });

  test("claim description states the lease rule; adopt_project is stdio-only", () => {
    const d = TOOLS.find((t) => t.name === "narada_claim")!.description;
    expect(d).toContain("default 900s, max 86400s");
    expect(d).toContain("extended by narada_heartbeat or by narada_post_event carrying claim_id");
    expect(d).toContain("call narada_claim again");
    expect(listTools("stdio").some((t) => t.name === "adopt_project")).toBe(true);
    expect(listTools("http").some((t) => t.name === "adopt_project")).toBe(false);
    expect(call("adopt_project", { repoPath: "/tmp", projectName: P }, "http").isError).toBe(true);
  });
});

describe("validation", () => {
  test("bad project name and missing agent return isError, not throw", () => {
    const bad = call("narada_post_event", { project: "../etc", agent: "x", type: "progress", summary: "s" });
    expect(bad.isError).toBe(true);
    expect(text(bad)).toContain("project");
    const noAgent = call("narada_post_event", { project: P, type: "progress", summary: "s" });
    expect(noAgent.isError).toBe(true);
    expect(text(noAgent)).toContain("agent");
  });

  test("spoofable event types are rejected", () => {
    expect(call("narada_post_event", { project: P, agent: "x", type: "claimed", summary: "s" }).isError).toBe(true);
  });

  test("structured output is mirrored as JSON text", () => {
    const r = call("narada_create_task", { project: P, agent: "x", title: "t" });
    expect(JSON.parse(text(r))).toEqual(r.structuredContent!);
  });
});

describe("tasks, claims and leases", () => {
  test("full loop: handoff -> claim -> events -> issue -> handoff -> release", () => {
    const { task_id } = ok("narada_create_task", { project: P, agent: "Claude Code", title: "ship" });
    const claim = ok("narada_claim", { project: P, agent: "claude_code", task_id });
    expect(claim.claim_id).toMatch(/^[0-9a-f-]{36}$/);
    ok("narada_post_event", { project: P, agent: "Claude Code", type: "progress", summary: "half", claim_id: claim.claim_id });
    ok("narada_open_issue", { project: P, agent: "Claude Code", severity: "warn", title: "flaky" });
    ok("narada_write_handoff", { project: P, agent: "Claude Code", to_agent: "codex", summary: "done part", next_steps: "rest" });
    expect(ok("narada_unclaim", { project: P, agent: "Claude Code", claim_id: claim.claim_id, done: true })).toEqual({ task_id, status: "done" });
    const types = events({}).events.map((e: any) => e.type);
    expect(types).toEqual(["claimed", "progress", "issue", "handoff", "done"]);
    expect(ok("narada_get_handoff", { project: P }).handoff).toContain("done part");
  });

  test("agent is canonicalized in events", () => {
    ok("narada_post_event", { project: P, agent: "claude-code", type: "progress", summary: "s" });
    expect(events({}).events[0].actor).toBe("Claude Code");
  });

  test("conflict names the owner and expiry", () => {
    const { task_id } = ok("narada_create_task", { project: P, agent: "a", title: "t" });
    const c = ok("narada_claim", { project: P, agent: "Grok", task_id });
    const r = call("narada_claim", { project: P, agent: "Codex", task_id });
    expect(r.isError).toBe(true);
    expect(text(r)).toContain("Grok");
    expect(text(r)).toContain(c.expires_at);
  });

  test("re-claim by the same agent returns the same handle", () => {
    const { task_id } = ok("narada_create_task", { project: P, agent: "a", title: "t" });
    const a = ok("narada_claim", { project: P, agent: "Grok", task_id });
    expect(ok("narada_claim", { project: P, agent: "grok", task_id }).claim_id).toBe(a.claim_id);
  });

  test("post_event with claim_id extends the lease; heartbeat too", () => {
    let now = Date.now();
    store.clock = () => now;
    try {
      const { task_id } = ok("narada_create_task", { project: P, agent: "a", title: "t" });
      const c = ok("narada_claim", { project: P, agent: "Grok", task_id, ttl_seconds: 100 });
      now += 90_000;
      const p = ok("narada_post_event", { project: P, agent: "Grok", type: "progress", summary: "s", claim_id: c.claim_id, });
      expect(Date.parse(p.claim_expires_at)).toBeGreaterThan(Date.parse(c.expires_at));
      now += 800_000;
      const hb = ok("narada_heartbeat", { project: P, agent: "Grok", claim_id: c.claim_id, ttl_seconds: 100 });
      expect(Date.parse(hb.expires_at)).toBe(now + 100_000);
    } finally {
      store.clock = () => Date.now();
    }
  });

  test("expired and unknown handles give recovery text; takeover works", () => {
    let now = Date.now();
    store.clock = () => now;
    try {
      const { task_id } = ok("narada_create_task", { project: P, agent: "a", title: "t" });
      const c = ok("narada_claim", { project: P, agent: "Grok", task_id, ttl_seconds: 10 });
      now += 11_000;
      for (const [name, extra] of [["narada_heartbeat", {}], ["narada_post_event", { type: "progress", summary: "s" }], ["narada_unclaim", {}]] as const) {
        const r = call(name, { project: P, agent: "Grok", claim_id: c.claim_id, ...extra });
        expect(r.isError).toBe(true);
        expect(text(r)).toContain("call narada_claim again");
      }
      const unknown = call("narada_heartbeat", { project: P, agent: "Grok", claim_id: "nope" });
      expect(unknown.isError).toBe(true);
      expect(ok("narada_claim", { project: P, agent: "Codex", task_id }).claim_id).not.toBe(c.claim_id);
    } finally {
      store.clock = () => Date.now();
    }
  });

  test("a dispatched agent may heartbeat and post on the supervisor claim it was handed", () => {
    const { task_id } = ok("narada_create_task", { project: P, agent: "a", title: "t" });
    const c = ok("narada_claim", { project: P, agent: "supervisor:codex:abc", task_id });
    const saved = process.env.NARADA_CLAIM_ID;
    try {
      delete process.env.NARADA_CLAIM_ID;
      expect(text(call("narada_heartbeat", { project: P, agent: "Codex", claim_id: c.claim_id }))).toContain("claim_not_owned");
      process.env.NARADA_CLAIM_ID = c.claim_id;
      expect(call("narada_heartbeat", { project: P, agent: "Codex", claim_id: c.claim_id }).isError).toBeFalsy();
      expect(call("narada_post_event", { project: P, agent: "Codex", type: "progress", summary: "s", claim_id: c.claim_id }).isError).toBeFalsy();
      // Delegation never covers releasing the claim, other transports, or other claims.
      expect(call("narada_unclaim", { project: P, agent: "Codex", claim_id: c.claim_id }).isError).toBe(true);
      expect(call("narada_heartbeat", { project: P, agent: "Codex", claim_id: c.claim_id }, "http").isError).toBe(true);
      process.env.NARADA_CLAIM_ID = "some-other-claim";
      expect(call("narada_heartbeat", { project: P, agent: "Codex", claim_id: c.claim_id }).isError).toBe(true);
    } finally {
      if (saved === undefined) delete process.env.NARADA_CLAIM_ID;
      else process.env.NARADA_CLAIM_ID = saved;
    }
  });

  test("a claim handle for another project or agent is refused", () => {
    const { task_id } = ok("narada_create_task", { project: P, agent: "a", title: "t" });
    const c = ok("narada_claim", { project: P, agent: "Grok", task_id });
    const wrongAgent = call("narada_unclaim", { project: P, agent: "Codex", claim_id: c.claim_id });
    expect(wrongAgent.isError).toBe(true);
    expect(text(wrongAgent)).toContain("Grok");
    expect(call("narada_heartbeat", { project: "other", agent: "Grok", claim_id: c.claim_id }).isError).toBe(true);
  });
});

describe("idempotency via client_event_id", () => {
  test("post_event, open_issue, create_task, write_handoff, unclaim", () => {
    const ev = { project: P, agent: "x", type: "progress", summary: "s", client_event_id: "e1" };
    expect(ok("narada_post_event", ev).deduped).toBe(false);
    expect(ok("narada_post_event", ev).deduped).toBe(true);

    const iss = { project: P, agent: "x", severity: "error", title: "boom", client_event_id: "i1" };
    expect(ok("narada_open_issue", iss).issue_id).toBe(ok("narada_open_issue", iss).issue_id);
    expect(ok("narada_list_tasks", { project: P }).open_issues).toHaveLength(1);

    const t = { project: P, agent: "x", title: "once", client_event_id: "t1" };
    expect(ok("narada_create_task", t).task_id).toBe(ok("narada_create_task", t).task_id);
    expect(ok("narada_list_tasks", { project: P }).tasks).toHaveLength(1);

    const h = { project: P, agent: "x", to_agent: "Codex", summary: "s", client_event_id: "h1" };
    expect(ok("narada_write_handoff", h).deduped).toBe(false);
    expect(ok("narada_write_handoff", h).deduped).toBe(true);

    const task_id = ok("narada_list_tasks", { project: P }).tasks[0].id;
    const c = ok("narada_claim", { project: P, agent: "x", task_id });
    const u = { project: P, agent: "x", claim_id: c.claim_id, client_event_id: "u1" };
    expect(ok("narada_unclaim", u)).toEqual(ok("narada_unclaim", u));

    const types = events({}).events.map((e: any) => e.type);
    expect(types.filter((t: string) => t === "progress")).toHaveLength(1);
    expect(types.filter((t: string) => t === "issue")).toHaveLength(1);
    expect(types.filter((t: string) => t === "handoff")).toHaveLength(1);
    expect(types.filter((t: string) => t === "unclaimed")).toHaveLength(1);
  });
});

describe("read tools and vault mappings", () => {
  test("status returns projects and the attention set", () => {
    ok("narada_post_event", { project: P, agent: "x", type: "blocked", summary: "stuck" });
    const s = ok("narada_status", {});
    expect(s.projects.some((p: any) => p.name === P)).toBe(true);
    expect(s.attention).toContainEqual({ project: P, reasons: ["blocked"] });
  });

  test("get_events cursor and limit", () => {
    for (const s of ["a", "b", "c"]) ok("narada_post_event", { project: P, agent: "x", type: "progress", summary: s });
    const first = events({ limit: 2 });
    expect(first.events.map((e: any) => e.summary)).toEqual(["a", "b"]);
    const rest = ok("narada_get_events", { project: P, since_id: first.last_id });
    expect(rest.events.map((e: any) => e.summary)).toEqual(["c"]);
  });

  test("context, search, snapshot", () => {
    expect(ok("narada_get_context", { project: P, view: "full" }).prd).toContain("test");
    const b = ok("narada_get_context", { project: P });
    expect(b.view).toBe("brief");
    expect(b.brief).toContain("## Open questions");
    expect(b.prd).toBeUndefined();
    expect(call("narada_get_context", { project: "missing-proj" }).isError).toBe(true);
    expect(ok("narada_search", { query: "zzz-nothing-zzz" }).output).toBeString();
    const png = Buffer.from("iVBORw0KGgoAAAANSUhEUgAAAAEAAAABCAYAAAAfFcSJAAAADUlEQVR42mNkYPhfDwAChwGA60e6kgAAAABJRU5ErkJggg==", "base64");
    const img = path.join(home, "s.png");
    fs.writeFileSync(img, png);
    expect(call("narada_snapshot", { project: P, agent: "x", caption: "c", image_path: img }, "http").isError).toBe(true);
    expect(ok("narada_snapshot", { project: P, agent: "x", caption: "c", image_base64: png.toString("base64") }).image).toBeString();
  });

  test("legacy aliases still work", () => {
    expect(text(call("list_projects", {}))).toContain(P);
    expect(text(call("get_project_context", { projectName: P }))).toContain("00-PRD.md");
    expect(text(call("log_progress", { projectName: P, agentName: "Grok", status: "in_progress", milestoneOrTask: "m", pmSummary: "s" }))).toContain("Logged progress");
    expect(text(call("create_handoff", { projectName: P, fromAgent: "Grok", toAgent: "Codex", workCompleted: "w", nextSteps: "n" }))).toContain("Created handoff");
    expect(text(call("get_latest_handoff", { projectName: P }))).toContain("w");
    expect(text(call("search_vault", { query: "zzz" }))).toContain("engine=");
  });
});

describe("store additions", () => {
  test("once runs fn a single time per key; maxEventId tracks appends", () => {
    let runs = 0;
    expect(store.once("k", () => ++runs)).toBe(1);
    expect(store.once("k", () => ++runs)).toBe(1);
    const before = store.maxEventId();
    store.appendEvent({ project: P, actor: "x", type: "progress" });
    expect(store.maxEventId()).toBe(before + 1);
  });

  test("postEventWithClaim rejects a claim from another project", () => {
    const id = store.createTask(P, "t");
    const c = store.claimTask({ project: P, taskId: id, agent: "Grok" });
    expect(() => store.postEventWithClaim(c.claimId, { project: "elsewhere", actor: "Grok", type: "progress" })).toThrow(/claim_expired/);
  });
});
