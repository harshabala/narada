import { describe, expect, test } from "bun:test";
import * as fs from "node:fs";
import * as os from "node:os";
import * as path from "node:path";
import { migrateLegacyVaultIfNeeded, writeConfig } from "./config.ts";
import {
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
  test("clean HOME resolves to ~/.narada/export even if unmigrated iCloud dir exists", () => {
    const h = home();
    expect(resolveVault({}, h)).toEqual({
      path: path.join(h, ".narada", "export"),
      source: "default",
    });
    fs.mkdirSync(path.join(h, ICLOUD, "My Projects"), { recursive: true });
    expect(resolveVault({}, h)).toEqual({
      path: path.join(h, ".narada", "export"),
      source: "default",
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

  test("migrated legacy iCloud vault resolves via config and sets obsidian_vault", () => {
    const h = home();
    const icloudRoot = path.join(h, ICLOUD);
    fs.mkdirSync(path.join(icloudRoot, "My Projects"), { recursive: true });

    const mig = migrateLegacyVaultIfNeeded({}, h);
    expect(mig).toEqual({ migrated: true, path: icloudRoot });
    expect(resolveVault({}, h)).toEqual({ path: icloudRoot, source: "config" });
    expect(resolveObsidianVault({}, h)).toBe(icloudRoot);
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

  test("paths.ts re-exports resolveBunBin and resolveNaradaBin", () => {
    const h = home();
    expect(resolveBunBin({ NARADA_BUN_BIN: "/custom/bun" }, h)).toBe("/custom/bun");
    expect(resolveNaradaBin({ NARADA_BIN: "/custom/narada" }, h)).toBe("/custom/narada");
  });
});
