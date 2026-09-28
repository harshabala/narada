import { describe, expect, test } from "bun:test";
import * as fs from "node:fs";
import * as os from "node:os";
import * as path from "node:path";
import { resolveVault } from "./paths.ts";

const home = () => fs.mkdtempSync(path.join(os.tmpdir(), "narada-paths-"));
const ICLOUD = "Library/Mobile Documents/iCloud~md~obsidian/Documents";

describe("resolveVault", () => {
  test("clean HOME resolves to ~/.narada/export", () => {
    const h = home();
    expect(resolveVault({}, h)).toEqual({ path: path.join(h, ".narada", "export"), source: "default" });
  });

  test("existing iCloud directory equals the legacy default", () => {
    const h = home();
    fs.mkdirSync(path.join(h, ICLOUD), { recursive: true });
    expect(resolveVault({}, h)).toEqual({ path: path.join(h, ICLOUD), source: "icloud" });
  });

  test("OBSIDIAN_VAULT_PATH wins over everything", () => {
    const h = home();
    fs.mkdirSync(path.join(h, ICLOUD), { recursive: true });
    expect(resolveVault({ OBSIDIAN_VAULT_PATH: "/x/vault", NARADA_EXPORT_DIR: "/y" }, h)).toEqual({ path: "/x/vault", source: "env" });
  });

  test("NARADA_EXPORT_DIR beats the default but not iCloud", () => {
    const h = home();
    expect(resolveVault({ NARADA_EXPORT_DIR: "/y" }, h)).toEqual({ path: "/y", source: "export-dir" });
    fs.mkdirSync(path.join(h, ICLOUD), { recursive: true });
    expect(resolveVault({ NARADA_EXPORT_DIR: "/y" }, h).source).toBe("icloud");
  });
});
