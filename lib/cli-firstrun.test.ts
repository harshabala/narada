import { describe, expect, test } from "bun:test";
import { spawnSync } from "node:child_process";
import * as fs from "node:fs";
import * as os from "node:os";
import * as path from "node:path";

const CLI = path.join(import.meta.dir, "..", "cli.ts");
const tmp = (p: string) => fs.mkdtempSync(path.join(os.tmpdir(), p));

function env() {
  const home = tmp("narada-fr-home-");
  return {
    home,
    vars: {
      ...process.env,
      HOME: home,
      NARADA_HOME: path.join(home, ".narada"),
      OBSIDIAN_VAULT_PATH: path.join(home, "vault"),
      NARADA_SKIP_VAULT_GIT: "1",
    } as Record<string, string>,
  };
}
const run = (vars: Record<string, string>, args: string[], cwd?: string) =>
  spawnSync("bun", ["run", CLI, ...args], { encoding: "utf-8", env: vars, cwd });

function repo(parent: string, name: string, files: string[]) {
  const dir = path.join(parent, name);
  fs.mkdirSync(path.join(dir, ".git"), { recursive: true });
  for (const f of files) fs.writeFileSync(path.join(dir, f), "x");
  return dir;
}

describe("narada init <dir>", () => {
  test("creates project.toml, registers, creates project files, never overwrites", () => {
    const { home, vars } = env();
    const dir = repo(home, "My Repo", []);
    const r = run(vars, ["init", dir]);
    expect(r.status).toBe(0);
    expect(r.stdout).toContain(`narada adopt ${dir} My Repo`);
    const toml = path.join(dir, ".narada", "project.toml");
    const first = fs.readFileSync(toml, "utf-8");
    expect(first).toContain('id = "My Repo"');
    expect(fs.existsSync(path.join(vars.OBSIDIAN_VAULT_PATH!, "My Projects", "My Repo", "01-Dashboard.md"))).toBe(true);
    const projects = run(vars, ["projects"]);
    expect(projects.stdout).toContain(dir);
    fs.writeFileSync(toml, `${first}# edited
`);
    const before = fs.readFileSync(toml, "utf-8");
    expect(run(vars, ["init", dir]).status).toBe(0);
    expect(fs.readFileSync(toml, "utf-8")).toBe(before);
  });

  test("a plain name keeps the old vault-only behavior", () => {
    const { vars } = env();
    const r = run(vars, ["init", "plain-name", "a goal"]);
    expect(r.status).toBe(0);
    expect(r.stdout).toContain("initialized in Obsidian");
    expect(fs.existsSync(path.join(vars.OBSIDIAN_VAULT_PATH!, "My Projects", "plain-name", "00-PRD.md"))).toBe(true);
  });

  test("a clean HOME uses ~/.narada/export", () => {
    const { home, vars } = env();
    delete vars.OBSIDIAN_VAULT_PATH;
    const dir = repo(home, "proj", []);
    expect(run(vars, ["init", dir]).status).toBe(0);
    expect(fs.existsSync(path.join(home, ".narada", "export", "My Projects", "proj", "01-Dashboard.md"))).toBe(true);
  });
});

describe("narada discover", () => {
  test("finds repos with markers one level deep, --add registers them", () => {
    const { home, vars } = env();
    const root = path.join(home, "code");
    fs.mkdirSync(root);
    repo(root, "a", ["AGENTS.md"]);
    repo(root, "b", ["CLAUDE.md"]);
    repo(root, "c", []);
    fs.mkdirSync(path.join(root, "d", "nested", ".git"), { recursive: true });
    const dry = run(vars, ["discover", "--root", root]);
    expect(dry.stdout).toContain("Found 2 candidates");
    expect(dry.stdout).not.toContain(path.join(root, "c"));
    expect(run(vars, ["projects"]).stdout).not.toContain(path.join(root, "a"));
    run(vars, ["discover", "--root", root, "--add"]);
    const list = run(vars, ["projects"]).stdout;
    expect(list).toContain(path.join(root, "a"));
    expect(list).toContain(path.join(root, "b"));
  });

  test("empty state names the path and the fix", () => {
    const { home, vars } = env();
    const root = path.join(home, "empty");
    fs.mkdirSync(root);
    const r = run(vars, ["discover", "--root", root]);
    expect(r.stdout).toContain(root);
    expect(r.stdout).toContain("narada init .");
  });
});

describe("narada doctor", () => {
  test("names the source that decided the vault path", () => {
    const { vars } = env();
    const r = run(vars, ["doctor"]);
    expect(r.stdout).toMatch(/vault-source — OBSIDIAN_VAULT_PATH/);
  });
});

describe("narada rebuild", () => {
  test("regenerates deleted markdown from the store, in either mode", () => {
    const { vars } = env();
    run(vars, ["init", "reb", "goal"]);
    run(vars, ["progress", "reb", "--agent", "codex", "--status", "blocked", "--summary", "stuck"]);
    const dash = path.join(vars.OBSIDIAN_VAULT_PATH!, "My Projects", "reb", "01-Dashboard.md");
    fs.rmSync(dash);
    const r = run(vars, ["rebuild", "reb"]);
    expect(r.status).toBe(0);
    expect(fs.readFileSync(dash, "utf-8")).toContain("stuck");
    fs.rmSync(dash);
    expect(run({ ...vars, NARADA_PROJECTION: "store" }, ["rebuild", "--all"]).stdout).toContain("reb: regenerated");
    expect(fs.existsSync(dash)).toBe(true);
    expect(run(vars, ["rebuild"]).status).toBe(1);
  });
});
