import { afterEach, beforeEach, expect, test } from "bun:test";
import * as fs from "node:fs";
import * as os from "node:os";
import * as path from "node:path";
import { Store } from "./store.ts";

const CLI = path.join(import.meta.dir, "..", "cli.ts");
let home: string;
let vault: string;
let root: string;
let env: Record<string, string>;

beforeEach(() => {
  home = fs.mkdtempSync(path.join(os.tmpdir(), "narada-supcli-home-"));
  vault = fs.mkdtempSync(path.join(os.tmpdir(), "narada-supcli-vault-"));
  root = fs.mkdtempSync(path.join(os.tmpdir(), "narada-supcli-root-"));
  env = { ...(process.env as Record<string, string>), NARADA_HOME: home, OBSIDIAN_VAULT_PATH: vault, NARADA_SKIP_VAULT_GIT: "1" };
  delete env.NARADA_DB_PATH;
});
afterEach(() => {
  for (const d of [home, vault, root]) fs.rmSync(d, { recursive: true, force: true });
});

const cli = (args: string[], extra: Record<string, string> = {}) =>
  Bun.spawn(["bun", CLI, ...args], { env: { ...env, ...extra }, stdout: "pipe", stderr: "pipe" });

async function run(args: string[], extra: Record<string, string> = {}) {
  const p = cli(args, extra);
  const [out, err] = await Promise.all([new Response(p.stdout).text(), new Response(p.stderr).text()]);
  return { code: await p.exited, out, err };
}

const events = () => {
  const s = new Store(path.join(home, "narada.db"));
  const e = s.listEvents({ project: "cliproj" }).filter((x) => x.actor.toLowerCase().startsWith("supervisor"));
  s.close();
  return e;
};

test("supervise --once --executor fake runs one cycle end to end", async () => {
  await run(["init", "cliproj", "cli goal"]);
  await run(["task", "add", "cliproj", "do a thing"]);
  const r = await run(["supervise", "cliproj", "--once", "--executor", "fake", "--root", root]);
  expect(r.err).toBe("");
  expect(r.code).toBe(0);
  expect(r.out).toMatch(/cliproj: cycle task=t_\w+ ok: fake executor completed: do a thing/);
  expect(events().map((e) => e.type)).toEqual(["claimed", "handoff", "cycle_started", "progress", "done"]);
  const handoff = fs.readFileSync(path.join(vault, "My Projects", "cliproj", "02-Handoff.md"), "utf-8");
  expect(handoff).toContain("## Evidence");
});

test("unknown executor lists the registered ones", async () => {
  const r = await run(["supervise", "cliproj", "--once", "--executor", "nope", "--root", root]);
  expect(r.code).toBe(1);
  expect(r.err).toMatch(/Registered: .*\bfake\b/);
});

test("two supervise --once processes racing on one task run the executor exactly once", async () => {
  await run(["init", "cliproj", "cli goal"]);
  await run(["task", "add", "cliproj", "contended"]);
  const slow = { NARADA_FAKE_EXECUTOR_DELAY_MS: "1500" };
  const args = ["supervise", "cliproj", "--once", "--executor", "fake", "--root", root];
  const [a, b] = await Promise.all([run(args, slow), run(args, slow)]);
  expect(a.code).toBe(0);
  expect(b.code).toBe(0);
  expect(events().filter((e) => e.type === "cycle_started")).toHaveLength(1);
  expect([a.out, b.out].filter((o) => o.includes("cycle task="))).toHaveLength(1);
}, 30000);

test("SIGTERM aborts a hanging executor, releases the claim, exits 0", async () => {
  await run(["init", "cliproj", "cli goal"]);
  await run(["task", "add", "cliproj", "hang"]);
  const p = cli(["supervise", "cliproj", "--executor", "fake", "--root", root, "--interval", "1"], { NARADA_FAKE_EXECUTOR_MODE: "hang" });
  const deadline = Date.now() + 15000;
  while (!events().some((e) => e.type === "cycle_started") && Date.now() < deadline) await Bun.sleep(100);
  p.kill("SIGTERM");
  expect(await p.exited).toBe(0);
  expect(events().at(-1)?.type).toBe("unclaimed");
}, 30000);
