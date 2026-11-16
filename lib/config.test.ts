import { describe, expect, test } from "bun:test";
import * as fs from "node:fs";
import * as os from "node:os";
import * as path from "node:path";
import {
  configPath,
  LEGACY_ICLOUD_DOC_REL,
  LEGACY_PROJECTS_DIR_NAME,
  loadConfig,
  migrateLegacyVaultIfNeeded,
  resolveBunBin,
  resolveNaradaBin,
  validateConfig,
  writeConfig,
} from "./config.ts";

function makeTempHome(): string {
  return fs.mkdtempSync(path.join(os.tmpdir(), "narada-config-test-"));
}

describe("config.ts", () => {
  test("configPath uses NARADA_HOME when set, else ~/.narada/config.toml", () => {
    const h = makeTempHome();
    expect(configPath({}, h)).toBe(path.join(h, ".narada", "config.toml"));
    expect(configPath({ NARADA_HOME: "/custom/narada" }, h)).toBe("/custom/narada/config.toml");
  });

  test("loadConfig returns {} when config.toml is missing or blank", () => {
    const h = makeTempHome();
    expect(loadConfig({}, h)).toEqual({});
    const file = configPath({}, h);
    fs.mkdirSync(path.dirname(file), { recursive: true });
    fs.writeFileSync(file, "   \n  ");
    expect(loadConfig({}, h)).toEqual({});
  });

  test("writeConfig writes mode 0600 inside 0700 parent dir and round-trips all fields", () => {
    const h = makeTempHome();
    const cfg = {
      export_dir: "/tmp/narada-export",
      projection: "off" as const,
      open_command: "code -r",
      obsidian_vault: "/tmp/obsidian-vault",
      port: 4545,
      bun_path: "/opt/homebrew/bin/bun",
      narada_path: "/usr/local/bin/narada",
    };
    const writtenPath = writeConfig(cfg, {}, h);
    expect(writtenPath).toBe(path.join(h, ".narada", "config.toml"));

    const fileMode = fs.statSync(writtenPath).mode & 0o777;
    const dirMode = fs.statSync(path.dirname(writtenPath)).mode & 0o777;
    expect(fileMode).toBe(0o600);
    expect(dirMode).toBe(0o700);

    expect(loadConfig({}, h)).toEqual(cfg);
  });

  test("loadConfig and validateConfig reject invalid TOML, unknown keys, bad projection, and bad port", () => {
    const h = makeTempHome();
    const file = configPath({}, h);
    fs.mkdirSync(path.dirname(file), { recursive: true });

    fs.writeFileSync(file, "port = [unclosed\n");
    expect(() => loadConfig({}, h)).toThrow(/not valid TOML/);

    fs.writeFileSync(file, 'unknown_field = "abc"\n');
    expect(() => loadConfig({}, h)).toThrow(/unknown key "unknown_field"/);

    fs.writeFileSync(file, 'projection = "invalid_mode"\n');
    expect(() => loadConfig({}, h)).toThrow(/projection must be one of/);

    for (const p of ["store", "vault", "dual", "off"] as const) {
      expect(validateConfig({ projection: p }).projection).toBe(p);
    }

    expect(() => validateConfig({ port: 0 })).toThrow(/port must be an integer between 1 and 65535/);
    expect(() => validateConfig({ port: 65536 })).toThrow(/port must be an integer between 1 and 65535/);
    expect(() => validateConfig({ port: -80 })).toThrow(/port must be an integer between 1 and 65535/);
    expect(() => validateConfig({ port: 4040.5 })).toThrow(/port must be an integer between 1 and 65535/);
    expect(() => validateConfig({ port: "4040" as any })).toThrow(/port must be an integer between 1 and 65535/);

    expect(() => validateConfig({ export_dir: "" })).toThrow(/export_dir must not be empty/);
    expect(() => validateConfig({ export_dir: "bad\nline" })).toThrow(/must not contain control characters/);
  });

  test("migrateLegacyVaultIfNeeded skips clean home and migrates existing iCloud My Projects non-destructively", () => {
    const cleanHome = makeTempHome();
    expect(migrateLegacyVaultIfNeeded({}, cleanHome)).toEqual({ migrated: false });
    expect(fs.existsSync(configPath({}, cleanHome))).toBe(false);

    const legacyHome = makeTempHome();
    const icloudRoot = path.join(legacyHome, LEGACY_ICLOUD_DOC_REL);
    const myProjects = path.join(icloudRoot, LEGACY_PROJECTS_DIR_NAME);
    const sentinelFile = path.join(myProjects, "Alpha", "00-PRD.md");
    fs.mkdirSync(path.dirname(sentinelFile), { recursive: true });
    fs.writeFileSync(sentinelFile, "# Alpha PRD\n");

    const res = migrateLegacyVaultIfNeeded({}, legacyHome);
    expect(res).toEqual({ migrated: true, path: icloudRoot });
    expect(fs.existsSync(sentinelFile)).toBe(true);
    expect(fs.readFileSync(sentinelFile, "utf-8")).toBe("# Alpha PRD\n");

    const loaded = loadConfig({}, legacyHome);
    expect(loaded).toEqual({
      export_dir: icloudRoot,
    });
    expect(fs.statSync(configPath({}, legacyHome)).mode & 0o777).toBe(0o600);

    // Second call must not overwrite existing config.toml
    writeConfig({ export_dir: "/custom/override" }, {}, legacyHome);
    expect(migrateLegacyVaultIfNeeded({}, legacyHome)).toEqual({ migrated: false });
    expect(loadConfig({}, legacyHome).export_dir).toBe("/custom/override");
  });

  test("resolveBunBin follows NARADA_BUN_BIN > config.bun_path > Bun.which > execPath > ~/.bun/bin/bun", () => {
    const h = makeTempHome();
    const fakeBinDir = path.join(h, "bin");
    fs.mkdirSync(fakeBinDir, { recursive: true });
    const fakeBun = path.join(fakeBinDir, "bun");
    fs.writeFileSync(fakeBun, "#!/bin/sh\n", { mode: 0o755 });
    fs.chmodSync(fakeBun, 0o755);

    // 1. Fallback when PATH is empty and execPath is not bun
    expect(resolveBunBin({ PATH: "" }, h, "/usr/bin/node")).toBe(path.join(h, ".bun/bin/bun"));

    // 2. execPath when PATH is empty and execPath ends with bun
    expect(resolveBunBin({ PATH: "" }, h, "/opt/custom/bin/bun")).toBe("/opt/custom/bin/bun");

    // 3. Bun.which("bun") when found in PATH
    expect(resolveBunBin({ PATH: fakeBinDir }, h, "/opt/custom/bin/bun")).toBe(fakeBun);

    // 4. config.toml bun_path beats PATH and execPath
    writeConfig({ bun_path: "/from/config/bun" }, {}, h);
    expect(resolveBunBin({ PATH: fakeBinDir }, h, "/opt/custom/bin/bun")).toBe("/from/config/bun");

    // 5. NARADA_BUN_BIN beats everything
    expect(
      resolveBunBin({ NARADA_BUN_BIN: "/from/env/bun", PATH: fakeBinDir }, h, "/opt/custom/bin/bun"),
    ).toBe("/from/env/bun");
  });

  test("resolveNaradaBin follows NARADA_BIN > config.narada_path > Bun.which > ~/.local/bin/narada", () => {
    const h = makeTempHome();
    const fakeBinDir = path.join(h, "bin");
    fs.mkdirSync(fakeBinDir, { recursive: true });
    const fakeNarada = path.join(fakeBinDir, "narada");
    fs.writeFileSync(fakeNarada, "#!/bin/sh\n", { mode: 0o755 });
    fs.chmodSync(fakeNarada, 0o755);

    // 1. Fallback when PATH is empty
    expect(resolveNaradaBin({ PATH: "" }, h)).toBe(path.join(h, ".local/bin/narada"));

    // 2. Bun.which("narada") when in PATH
    expect(resolveNaradaBin({ PATH: fakeBinDir }, h)).toBe(fakeNarada);

    // 3. config.toml narada_path beats PATH
    writeConfig({ narada_path: "/from/config/narada" }, {}, h);
    expect(resolveNaradaBin({ PATH: fakeBinDir }, h)).toBe("/from/config/narada");

    // 4. NARADA_BIN beats everything
    expect(resolveNaradaBin({ NARADA_BIN: "/from/env/narada", PATH: fakeBinDir }, h)).toBe(
      "/from/env/narada",
    );
  });
});

describe("project_aliases", () => {
  test("round-trips through config.toml, keys lower-cased, empty by default, bad values rejected", () => {
    const h = makeTempHome();
    const env = { NARADA_HOME: h } as NodeJS.ProcessEnv;
    expect(loadConfig(env, h).project_aliases).toBeUndefined();
    writeConfig({ port: 4041, project_aliases: { "Path-To-10": "narada", "old-name": "Maya" } }, env, h);
    expect(loadConfig(env, h)).toEqual({ port: 4041, project_aliases: { "path-to-10": "narada", "old-name": "Maya" } });
    expect(() => validateConfig({ project_aliases: { a: 3 } })).toThrow();
    expect(() => validateConfig({ project_aliases: "x" })).toThrow();
  });
});
