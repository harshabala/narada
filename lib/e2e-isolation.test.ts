import { expect, test } from "bun:test";
import * as path from "node:path";

const SUITE = path.join(import.meta.dir, "..", "test_suite.ts");

// The e2e suite once created a real project in the user's export folder by talking to the live bridge on :4040.
test("e2e suite refuses to run against the live bridge port", () => {
  const res = Bun.spawnSync(["bun", "run", SUITE], {
    env: { ...process.env, NARADA_TEST_PORT: "4040" },
    stdout: "pipe",
    stderr: "pipe",
  });
  expect(res.exitCode).toBe(2);
  expect(res.stderr.toString()).toContain("Refusing to run the e2e suite");
});
