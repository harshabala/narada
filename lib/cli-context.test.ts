import { expect, test } from "bun:test";
import * as fs from "node:fs";
import * as os from "node:os";
import * as path from "node:path";
import { Store } from "./store.ts";

const ROOT = path.resolve(import.meta.dir, "..");

test("narada context prints the brief by default and the old files with --full", () => {
  const home = fs.mkdtempSync(path.join(os.tmpdir(), "narada-cli-context-"));
  const root = fs.mkdtempSync(path.join(os.tmpdir(), "narada-cli-context-repo-"));
  fs.writeFileSync(path.join(root, "PRODUCT.md"), "# P\n\n## Product Purpose\nShared memory for agents.\n");
  const db = path.join(home, "narada.db");
  const store = new Store(db);
  store.registerProject("Demo", root);
  store.close();

  const env = {
    ...process.env,
    NARADA_HOME: home,
    NARADA_DB_PATH: db,
    NARADA_SKIP_VAULT_GIT: "1",
    NARADA_EXPORT_DIR: path.join(home, "export"),
  };
  const run = (args: string[]) =>
    Bun.spawnSync(["bun", "cli.ts", "context", "Demo", ...args], {
      cwd: ROOT,
      env,
      stdout: "pipe",
      stderr: "pipe",
    });

  const brief = run([]);
  const out = new TextDecoder().decode(brief.stdout);
  expect(out.startsWith("# Project brief:")).toBe(true);
  expect(out).toContain("brief-id:");
  expect(out.length).toBeLessThan(9000);

  const full = run(["--full"]);
  expect(new TextDecoder().decode(full.stdout)).toContain("Context for:");
});
