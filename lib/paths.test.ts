import { describe, expect, test } from "bun:test";
import * as fs from "node:fs";
import * as os from "node:os";
import * as path from "node:path";
import { migrateLegacyVaultIfNeeded, writeConfig } from "./config.ts";
import {
  probeBridge,
  resolveBunBin,
  resolveNaradaBin,
  resolveObsidianVault,
  resolvePort,
  resolveVault,
  resolveVaultPath,
} from "./paths.ts";

const home = () => fs.mkdtempSync(path.join(os.tmpdir(), "narada-paths-"));
const ICLOUD = "Library/Mobile Documents/iCloud~md~obsidian/Documents";

describe("resolveVault & paths.ts", () => {
  test("clean HOME resolves to ~/.narada/export; once an iCloud vault exists it is pinned, never abandoned", () => {
    const h = home();
    expect(resolveVault({}, h)).toEqual({
      path: path.join(h, ".narada", "export"),
      source: "default",
    });
    fs.mkdirSync(path.join(h, ICLOUD, "My Projects"), { recursive: true });
    expect(resolveVault({}, h)).toEqual({
      path: path.join(h, ICLOUD),
      source: "config",
    });
  });

  test("precedence: NARADA_EXPORT_DIR > OBSIDIAN_VAULT_PATH > config.toml > ~/.narada/export", () => {
    const h = home();
    expect(resolveVault({}, h)).toEqual({
      path: path.join(h, ".narada", "export"),
      source: "default",
    });

    writeConfig({ export_dir: "/cfg/export" }, {}, h);
    expect(resolveVault({}, h)).toEqual({
      path: "/cfg/export",
      source: "config",
    });
    expect(resolveVaultPath({}, h)).toBe("/cfg/export");

    expect(resolveVault({ OBSIDIAN_VAULT_PATH: "/env/obsidian" }, h)).toEqual({
      path: "/env/obsidian",
      source: "env",
    });

    expect(
      resolveVault({ NARADA_EXPORT_DIR: "/env/export", OBSIDIAN_VAULT_PATH: "/env/obsidian" }, h),
    ).toEqual({
      path: "/env/export",
      source: "export-dir",
    });
  });

  test("migrated legacy iCloud vault resolves via config and does not set obsidian_vault", () => {
    const h = home();
    const icloudRoot = path.join(h, ICLOUD);
    fs.mkdirSync(path.join(icloudRoot, "My Projects"), { recursive: true });

    const mig = migrateLegacyVaultIfNeeded({}, h);
    expect(mig).toEqual({ migrated: true, path: icloudRoot });
    expect(resolveVault({}, h)).toEqual({ path: icloudRoot, source: "config" });
    expect(resolveObsidianVault({}, h)).toBeNull();
  });

  test("resolveObsidianVault checks OBSIDIAN_VAULT_PATH and config.obsidian_vault", () => {
    const h = home();
    expect(resolveObsidianVault({}, h)).toBeNull();

    writeConfig({ obsidian_vault: "/cfg/obsidian" }, {}, h);
    expect(resolveObsidianVault({}, h)).toBe("/cfg/obsidian");

    expect(resolveObsidianVault({ OBSIDIAN_VAULT_PATH: "/env/obsidian" }, h)).toBe("/env/obsidian");
  });

  test("resolvePort follows PORT env > config.port > 4040", () => {
    const h = home();
    expect(resolvePort({}, h)).toBe(4040);

    writeConfig({ port: 5150 }, {}, h);
    expect(resolvePort({}, h)).toBe(5150);

    expect(resolvePort({ PORT: "6060" }, h)).toBe(6060);
    expect(resolvePort({ PORT: "invalid" }, h)).toBe(5150);
    expect(resolvePort({ PORT: "0" }, h)).toBe(5150);
  });

  test("probeBridge is ok only when JSON name is narada-bridge", async () => {
    const json = (body: unknown, status = 200) =>
      new Response(JSON.stringify(body), { status, headers: { "Content-Type": "application/json" } });
    const fakeFetch = (fn: (...args: any[]) => Promise<Response>) => fn as unknown as typeof fetch;

    const ok = await probeBridge(4040, {
      fetch: fakeFetch(async () => json({ name: "narada-bridge", status: "active", pid: 12, exportAccess: "ok" })),
    });
    expect(ok).toEqual({
      ok: true,
      foreign: false,
      port: 4040,
      name: "narada-bridge",
      status: "active",
      pid: 12,
      exportAccess: "ok",
    });

    const foreign = await probeBridge(4040, {
      fetch: fakeFetch(async () => json({ name: "nginx" })),
    });
    expect(foreign.ok).toBe(false);
    expect(foreign.foreign).toBe(true);
    expect(foreign.name).toBe("nginx");

    const down = await probeBridge(9, {
      fetch: fakeFetch(async () => {
        throw new Error("ECONNREFUSED");
      }),
    });
    expect(down.ok).toBe(false);
    expect(down.foreign).toBe(false);
    expect(down.name).toBeNull();
  });

  test("probeBridge default port follows resolvePort (config.toml, PORT unset)", async () => {
    const h = home();
    writeConfig({ port: 5150 }, {}, h);
    let requested = "";
    const fakeFetch = (fn: (...args: any[]) => Promise<Response>) => fn as unknown as typeof fetch;
    const r = await probeBridge(undefined, {
      home: h,
      env: {},
      fetch: fakeFetch(async (url) => {
        requested = String(url);
        return new Response(JSON.stringify({ name: "narada-bridge", status: "active" }), {
          headers: { "Content-Type": "application/json" },
        });
      }),
    });
    expect(requested).toBe("http://127.0.0.1:5150/health");
    expect(r.ok).toBe(true);
    expect(r.port).toBe(5150);
  });

  test("probeBridge treats HTTP 200 without narada-bridge name as foreign", async () => {
    const fakeFetch = (fn: (...args: any[]) => Promise<Response>) => fn as unknown as typeof fetch;
    const r = await probeBridge(5150, {
      fetch: fakeFetch(async () => new Response("ok", { status: 200 })),
    });
    expect(r.ok).toBe(false);
    expect(r.foreign).toBe(true);
  });

  test("paths.ts re-exports resolveBunBin and resolveNaradaBin", () => {
    const h = home();
    expect(resolveBunBin({ NARADA_BUN_BIN: "/custom/bun" }, h)).toBe("/custom/bun");
    expect(resolveNaradaBin({ NARADA_BIN: "/custom/narada" }, h)).toBe("/custom/narada");
  });
});

describe("legacy Obsidian vault is kept, not silently abandoned", () => {
  const mkHome = (withLegacy: boolean) => {
    const home = fs.mkdtempSync(path.join(os.tmpdir(), "narada-legacy-home-"));
    if (withLegacy) fs.mkdirSync(path.join(home, "Library/Mobile Documents/iCloud~md~obsidian/Documents/My Projects/Proj"), { recursive: true });
    return home;
  };
  const legacyRoot = (home: string) => path.join(home, "Library/Mobile Documents/iCloud~md~obsidian/Documents");

  test("resolveVault pins the existing iCloud vault in config.toml instead of falling back to the empty default", () => {
    const home = mkHome(true);
    const first = resolveVault({}, home);
    expect(first).toEqual({ path: legacyRoot(home), source: "config" });
    expect(fs.readFileSync(path.join(home, ".narada", "config.toml"), "utf-8")).toContain(legacyRoot(home));
    expect(resolveVault({}, home)).toEqual(first);
    fs.rmSync(home, { recursive: true, force: true });
  });

  test("a clean home still gets the default export dir and no config is written", () => {
    const home = mkHome(false);
    expect(resolveVault({}, home)).toEqual({ path: path.join(home, ".narada", "export"), source: "default" });
    expect(fs.existsSync(path.join(home, ".narada", "config.toml"))).toBe(false);
    fs.rmSync(home, { recursive: true, force: true });
  });

  test("a user already living in the new default export dir is not moved back to iCloud", () => {
    const home = mkHome(true);
    fs.mkdirSync(path.join(home, ".narada", "export", "My Projects", "Real"), { recursive: true });
    expect(resolveVault({}, home).source).toBe("default");
    expect(fs.existsSync(path.join(home, ".narada", "config.toml"))).toBe(false);
    fs.rmSync(home, { recursive: true, force: true });
  });

  test("end to end through the real CLI: an existing iCloud vault machine keeps writing to iCloud", () => {
    const home = mkHome(true);
    const cli = path.join(import.meta.dir, "..", "cli.ts");
    const env = { PATH: process.env.PATH!, TMPDIR: process.env.TMPDIR ?? "/tmp", HOME: home, NARADA_SKIP_VAULT_GIT: "1", NARADA_SKIP_STORE: "1" };
    const run = (args: string[]) => Bun.spawnSync(["bun", "run", cli, ...args], { env, stdout: "pipe", stderr: "pipe" });
    const init = run(["init", "Kept", "goal"]);
    expect(init.exitCode).toBe(0);
    expect(fs.existsSync(path.join(legacyRoot(home), "My Projects", "Kept", "01-Dashboard.md"))).toBe(true);
    expect(fs.existsSync(path.join(home, ".narada", "export", "My Projects", "Kept"))).toBe(false);
    const doctor = new TextDecoder().decode(run(["doctor"]).stdout);
    expect(doctor).toContain("vault-source");
    expect(doctor).not.toContain("default export dir");
    fs.rmSync(home, { recursive: true, force: true });
  });
});
