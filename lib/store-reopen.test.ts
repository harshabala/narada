import { test, expect, afterEach } from "bun:test";
import fs from "node:fs";
import os from "node:os";
import path from "node:path";
import { openStore, closeStore } from "./store.ts";

afterEach(() => closeStore());

test("openStore hands out a working store after someone closed the shared one", () => {
  const dir = fs.mkdtempSync(path.join(os.tmpdir(), "narada-reopen-"));
  const file = path.join(dir, "narada.db");
  const first = openStore(file);
  first.close();
  const second = openStore(file);
  expect(() => second.db.query("SELECT 1").get()).not.toThrow();
});
