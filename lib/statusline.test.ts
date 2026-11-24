import { expect, test } from "bun:test";
import { spawnSync } from "node:child_process";
import path from "node:path";

const script = path.resolve(import.meta.dir, "../scripts/narada-statusline.ts");

test("prints the model line and exits 0 when the relay is closed", () => {
  const input = JSON.stringify({
    model: { display_name: "Opus" },
    rate_limits: { five_hour: { used_percentage: 42 }, seven_day: { used_percentage: 10 } },
  });
  const result = spawnSync("bun", ["run", script], { input, timeout: 300, encoding: "utf8" });
  expect(result.status).toBe(0);
  expect(result.stdout).toContain("Opus · 5h 42% · 7d 10%");
});

test("malformed stdin prints limits unknown and exits 0", () => {
  const result = spawnSync("bun", ["run", script], { input: "not json", timeout: 300, encoding: "utf8" });
  expect(result.status).toBe(0);
  expect(result.stdout).toContain("Claude · limits unknown");
});
