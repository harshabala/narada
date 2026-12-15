import { afterEach, beforeEach, describe, expect, test } from "bun:test";
import { spawnSync } from "node:child_process";
import * as fs from "node:fs";
import * as os from "node:os";
import * as path from "node:path";
import { installIngestHooks } from "../cli-commands/ingest.ts";
import { MAX_FILE_BYTES, ingestJsonl } from "./ingest.ts";
import { Store } from "./store.ts";

let root: string;
let store: Store;
let events: string;

const line = (o: Record<string, unknown>) =>
  JSON.stringify({
    client_event_id: "e1",
    ts: new Date().toISOString(),
    project: "Alpha",
    actor: "ci",
    type: "progress",
    summary: "tests passed",
    ...o,
  });
const write = (...lines: string[]) => fs.writeFileSync(events, lines.join("\n") + "\n");
const run = (expectProject?: string) => ingestJsonl(events, { store, expectProject, repoRoot: root });

beforeEach(() => {
  root = fs.realpathSync(fs.mkdtempSync(path.join(os.tmpdir(), "narada-ingest-")));
  fs.mkdirSync(path.join(root, ".narada"));
  events = path.join(root, ".narada/events.jsonl");
  store = new Store(path.join(root, "test.db"));
});
afterEach(() => {
  store.close();
  fs.rmSync(root, { recursive: true, force: true });
});

describe("ingestJsonl", () => {
  test("ingests a valid line and tags provenance", () => {
    write(line({ payload: { a: 1, ingested_from: "forged" }, extra: "ignored" }));
    const r = run("Alpha");
    expect(r).toMatchObject({ read: 1, inserted: 1, deduped: 0, rejected: [] });
    const [e] = store.listEvents({ project: "Alpha" });
    expect(e!.payload).toEqual({ a: 1, ingested_from: ".narada/events.jsonl" });
    expect(e!.actor).toBe("ci");
  });

  test("is idempotent", () => {
    write(line({}));
    run();
    expect(run()).toMatchObject({ inserted: 0, deduped: 1 });
    expect(store.listEvents().length).toBe(1);
  });

  test("one project cannot pre-claim another project's event id", () => {
    write(line({ project: "Evil", client_event_id: "e1" }));
    run();
    write(line({ project: "Alpha", client_event_id: "e1" }));
    expect(run("Alpha").inserted).toBe(1);
  });

  const cases: [string, Record<string, unknown>, RegExp][] = [
    ["missing client_event_id", { client_event_id: undefined }, /client_event_id/],
    ["long client_event_id", { client_event_id: "x".repeat(129) }, /too long/],
    ["bad project", { project: "../etc" }, /project/],
    ["empty actor", { actor: " " }, /actor/],
    ["long actor", { actor: "a".repeat(81) }, /actor/],
    ["unknown type", { type: "rm -rf" }, /type/],
    ["non-string summary", { summary: 5 }, /summary/],
    ["long summary", { summary: "s".repeat(8001) }, /summary/],
    ["unparseable ts", { ts: "yesterday-ish" }, /ts/],
    ["non-string ts", { ts: 5 }, /ts/],
    ["ts too old", { ts: new Date(Date.now() - 400 * 864e5).toISOString() }, /outside/],
    ["ts in the future", { ts: new Date(Date.now() + 3 * 864e5).toISOString() }, /outside/],
    ["array payload", { payload: [1] }, /payload/],
    ["big payload", { payload: { x: "y".repeat(65_000) } }, /payload/],
  ];
  for (const [name, patch, re] of cases) {
    test(`rejects ${name}`, () => {
      write(line(patch), line({ client_event_id: "good" }));
      const r = run();
      expect(r.inserted).toBe(1);
      expect(r.rejected.length).toBe(1);
      expect(r.rejected[0]!.line).toBe(1);
      expect(r.rejected[0]!.reason).toMatch(re);
    });
  }

  test("rejects invalid JSON and non-objects without blocking later lines", () => {
    write("{not json", "[1,2]", "null", line({}));
    const r = run();
    expect(r.rejected.map((x) => x.line)).toEqual([1, 2, 3]);
    expect(r.inserted).toBe(1);
  });

  test("rejects other-project events when expectProject is set", () => {
    write(line({ project: "Beta" }), line({ client_event_id: "e2" }));
    const r = run("Alpha");
    expect(r.rejected[0]!.reason).toMatch(/does not match/);
    expect(r.inserted).toBe(1);
    expect(store.listEvents({ project: "Beta" })).toEqual([]);
  });

  test("oversize line is rejected and the rest still ingested", () => {
    write(line({ summary: "z".repeat(70_000) }), line({ client_event_id: "e2" }));
    const r = run();
    expect(r.rejected[0]).toMatchObject({ line: 1 });
    expect(r.rejected[0]!.reason).toMatch(/exceeds/);
    expect(r.inserted).toBe(1);
  });

  test("oversize file is refused", () => {
    fs.writeFileSync(events, Buffer.alloc(MAX_FILE_BYTES + 1, 0x20));
    expect(() => run()).toThrow(/limit/);
  });

  test("symlink escaping the repo root is refused", () => {
    const outside = fs.mkdtempSync(path.join(os.tmpdir(), "narada-outside-"));
    const target = path.join(outside, "e.jsonl");
    fs.writeFileSync(target, line({}) + "\n");
    fs.rmSync(events, { force: true });
    fs.symlinkSync(target, events);
    expect(() => run()).toThrow(/outside the repository/);
    expect(store.listEvents()).toEqual([]);
    fs.rmSync(outside, { recursive: true, force: true });
  });

  test("symlink inside the repo is allowed", () => {
    fs.writeFileSync(path.join(root, "real.jsonl"), line({}) + "\n");
    fs.symlinkSync(path.join(root, "real.jsonl"), events);
    expect(run().inserted).toBe(1);
  });

  test("hostile lines have no side effects and do not crash", () => {
    const deep = "[".repeat(30_000) + "]".repeat(30_000);
    write(
      line({ summary: 'x"; touch PWNED' }),
      `{"client_event_id":"h2","ts":"${new Date().toISOString()}","project":"Alpha","actor":"a","type":"progress","summary":"s","payload":{"__proto__":{"polluted":true},"constructor":{"prototype":{"polluted":true}}}}`,
      `{"client_event_id":"h3","ts":"${new Date().toISOString()}","project":"Alpha","actor":"a","type":"progress","summary":"s","payload":{"d":${deep}}}`,
    );
    const r = run();
    expect(r.read).toBe(3);
    expect(({} as any).polluted).toBeUndefined();
    expect(fs.existsSync(path.join(root, "PWNED"))).toBe(false);
    expect(fs.existsSync(path.join(process.cwd(), "PWNED"))).toBe(false);
    const evs = store.listEvents();
    expect(evs[0]!.summary).toBe('x"; touch PWNED');
    expect(JSON.stringify(evs[1]!.payload)).not.toContain("polluted\":true},\"ingested");
    expect(Object.prototype.hasOwnProperty.call(evs[1]!.payload, "__proto__")).toBe(false);
  });

  test("handles a final line without a trailing newline", () => {
    fs.writeFileSync(events, line({}));
    expect(run().inserted).toBe(1);
  });
});

describe("ingest hooks", () => {
  const git = (repo: string, ...a: string[]) => spawnSync("git", ["-C", repo, ...a], { encoding: "utf-8" });

  test("install is idempotent and preserves existing hooks", () => {
    git(root, "init", "-q");
    const hooks = path.join(root, ".git/hooks");
    fs.mkdirSync(hooks, { recursive: true });
    fs.writeFileSync(path.join(hooks, "post-merge"), "#!/bin/sh\necho custom\n", { mode: 0o755 });
    installIngestHooks(root, "/nonexistent/narada");
    installIngestHooks(root, "/nonexistent/narada");
    const body = fs.readFileSync(path.join(hooks, "post-merge"), "utf-8");
    expect(body).toContain("echo custom");
    expect(body.split("# >>> narada ingest >>>").length).toBe(2);
    expect(fs.existsSync(path.join(hooks, "post-checkout"))).toBe(true);
  });

  test("hook runs ingest, and never executes a hostile project name", () => {
    git(root, "init", "-q");
    const fake = path.join(root, "fake-narada");
    fs.writeFileSync(fake, `#!/bin/sh\necho "$@" > "${root}/ran"\n`, { mode: 0o755 });
    installIngestHooks(root, fake);
    git(root, "config", "--local", "narada.project", 'x"; touch PWNED; echo "');
    fs.writeFileSync(events, "");
    for (const h of ["post-merge", "post-checkout"]) {
      const r = spawnSync("sh", [path.join(root, ".git/hooks", h)], { cwd: root, encoding: "utf-8" });
      expect(r.status).toBe(0);
    }
    expect(fs.existsSync(path.join(root, "PWNED"))).toBe(false);
    expect(fs.readFileSync(path.join(root, "ran"), "utf-8").trim()).toBe("ingest");
  });

  test("hook never fails the git operation when ingest fails", () => {
    git(root, "init", "-q");
    const fake = path.join(root, "fake-narada");
    fs.writeFileSync(fake, "#!/bin/sh\nexit 3\n", { mode: 0o755 });
    installIngestHooks(root, fake);
    git(root, "config", "--local", "narada.project", "Alpha");
    fs.writeFileSync(events, "");
    const r = spawnSync("sh", [path.join(root, ".git/hooks/post-merge")], { cwd: root });
    expect(r.status).toBe(0);
  });
});

describe("emit -> ingest via the real CLI", () => {
  test("round trip in an isolated NARADA_HOME", () => {
    const home = fs.mkdtempSync(path.join(os.tmpdir(), "narada-home-"));
    const env: Record<string, string | undefined> = { ...process.env, NARADA_HOME: home, NARADA_SKIP_VAULT_GIT: "1", GITHUB_RUN_ID: "" };
    // Other test files (e.g. tools.test.ts) set NARADA_DB_PATH on the shared process;
    // without this the CLI writes to that DB instead of $NARADA_HOME/narada.db.
    delete env.NARADA_DB_PATH;
    const cli = path.join(import.meta.dir, "..", "cli.ts");
    const bun = (...a: string[]) => spawnSync("bun", ["run", cli, ...a], { cwd: root, env, encoding: "utf-8" });
    spawnSync("git", ["-C", root, "init", "-q"]);
    spawnSync("git", ["-C", root, "config", "--local", "narada.project", "Alpha"]);

    const e = bun("emit", "Alpha", "--type", "blocked", "--summary", 'x"; touch PWNED', "--actor", "ci");
    expect(e.status).toBe(0);
    expect(bun("emit", "Alpha", "--type", "nope", "--summary", "s", "--actor", "ci").status).not.toBe(0);
    expect(bun("emit", "Bad/Name", "--type", "blocked", "--summary", "s", "--actor", "ci").status).not.toBe(0);
    expect((fs.statSync(events).mode & 0o777).toString(8)).toBe("644");
    expect(fs.readFileSync(events, "utf-8").trim().split("\n").length).toBe(1);

    const first = bun("ingest");
    expect(first.stdout).toContain("inserted 1");
    expect(bun("ingest").stdout).toContain("deduped 1");
    const db = new Store(path.join(home, "narada.db"));
    const [ev] = db.listEvents({ project: "Alpha" });
    expect(ev).toMatchObject({ type: "blocked", actor: "ci", summary: 'x"; touch PWNED' });
    db.close();
    expect(fs.existsSync(path.join(root, "PWNED"))).toBe(false);
    fs.rmSync(home, { recursive: true, force: true });
  });

  test("ingest fails clearly when no project is recorded", () => {
    const home = fs.mkdtempSync(path.join(os.tmpdir(), "narada-home-"));
    spawnSync("git", ["-C", root, "init", "-q"]);
    const r = spawnSync("bun", ["run", path.join(import.meta.dir, "..", "cli.ts"), "ingest"], {
      cwd: root,
      env: { ...process.env, NARADA_HOME: home },
      encoding: "utf-8",
    });
    expect(r.status).not.toBe(0);
    expect(r.stderr).toMatch(/No Narada project recorded/);
    fs.rmSync(home, { recursive: true, force: true });
  });
});
