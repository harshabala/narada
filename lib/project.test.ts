import { describe, expect, test } from "bun:test";
import * as fs from "node:fs";
import * as os from "node:os";
import * as path from "node:path";
import {
  DEFAULT_SUPERVISOR_CONFIG,
  initRepoProject,
  parseProjectToml,
  readProjectToml,
  sanitizeProjectId,
  serializeProjectToml,
  validateProjectToml,
  writeProjectToml,
} from "./project.ts";

const tmp = () => fs.mkdtempSync(path.join(os.tmpdir(), "narada-proj-"));
const put = (root: string, text: string) => {
  fs.mkdirSync(path.join(root, ".narada"), { recursive: true });
  fs.writeFileSync(path.join(root, ".narada", "project.toml"), text);
};

describe("project.toml", () => {
  test("round-trips the fixed schema including supervisor.autostart and executor", () => {
    const root = tmp();
    const data = {
      id: "narada",
      name: "Narada",
      goal: { description: 'say "hi" \\ there', check: "bun test" },
      supervisor: { autostart: true, executor: "claude", max_cycles: 20, max_minutes: 240, claim_ttl_s: 900 },
    };
    writeProjectToml(root, data);
    expect(readProjectToml(root)).toEqual(data);
    const text = fs.readFileSync(path.join(root, ".narada", "project.toml"), "utf-8");
    expect(text).toContain('executor = "claude"');
  });

  test("DEFAULT_SUPERVISOR_CONFIG defaults autostart to false", () => {
    expect(DEFAULT_SUPERVISOR_CONFIG.autostart).toBe(false);
    const root = tmp();
    const vault = tmp();
    const repo = initRepoProject(root, { vaultPath: vault });
    const text = fs.readFileSync(path.join(repo.root, ".narada", "project.toml"), "utf-8");
    expect(text).toContain("autostart = false");
    expect(readProjectToml(repo.root)?.supervisor?.autostart).toBe(false);
  });

  test("parses the documented example with comments", () => {
    const root = tmp();
    put(root, `id = "narada"            # name\nname = "Narada"\n[goal]\ndescription = "one sentence"\ncheck = "bun test"\n[supervisor]\nautostart = false\nmax_cycles = 20\nmax_minutes = 240\nclaim_ttl_s = 900\n`);
    expect(readProjectToml(root)?.supervisor?.claim_ttl_s).toBe(900);
    expect(readProjectToml(root)?.supervisor?.autostart).toBe(false);
  });

  test("missing file is null; write never overwrites", () => {
    const root = tmp();
    expect(readProjectToml(root)).toBeNull();
    writeProjectToml(root, { id: "a", name: "A" });
    expect(() => writeProjectToml(root, { id: "b", name: "B" })).toThrow(/not overwriting/);
    expect(readProjectToml(root)?.id).toBe("a");
  });

  test("rejects bad ids, unknown keys, wrong types and oversize values", () => {
    expect(() => validateProjectToml({ id: "../x", name: "x" })).toThrow(/valid project name/);
    expect(() => validateProjectToml({ id: "ok", extra: 1 })).toThrow(/unknown key/);
    expect(() => validateProjectToml({ id: 5 })).toThrow(/string/);
    expect(() => validateProjectToml({ id: "ok", goal: "x" })).toThrow(/table/);
    expect(() => validateProjectToml({ id: "ok", goal: { description: "x".repeat(2001) } })).toThrow(/too long/);
    expect(() => validateProjectToml({ id: "ok", goal: { check: "a\nb" } })).toThrow(/single line/);
    expect(() => validateProjectToml({ id: "ok", goal: { description: "a\u0001" } })).toThrow(/control/);
    expect(() => validateProjectToml({ id: "ok", supervisor: { max_cycles: "20" } })).toThrow(/integer/);
    expect(() => validateProjectToml({ id: "ok", supervisor: { max_cycles: 0 } })).toThrow(/integer/);
    expect(() => validateProjectToml({ id: "ok", supervisor: { autostart: "yes" } })).toThrow(/supervisor\.autostart must be a boolean/);
    expect(() => parseProjectToml('id = "ok"\n[supervisor]\nautostart = 1\n')).toThrow(/supervisor\.autostart must be a boolean/);
    expect(() => validateProjectToml({ id: "ok", supervisor: { executor: 123 } })).toThrow(/must be a string/);
    expect(() => validateProjectToml({ id: "ok", supervisor: { executor: "a".repeat(65) } })).toThrow(/too long/);
    expect(() => validateProjectToml({ id: "ok", supervisor: { executor: "bad\nexecutor" } })).toThrow(/control/);
    expect(() => validateProjectToml({ id: "ok", supervisor: { unknown_key: true } })).toThrow(/unknown supervisor key/);
    const root = tmp();
    put(root, "id = [");
    expect(() => readProjectToml(root)).toThrow(/not valid TOML/);
    put(root, `id = "x"\n${"# pad\n".repeat(20000)}`);
    expect(() => readProjectToml(root)).toThrow(/larger than/);
  });

  test("serializer output is valid TOML for hostile strings", () => {
    const text = serializeProjectToml({ id: "ok", name: "n", goal: { description: 'a"b \\ c' } });
    expect((Bun.TOML.parse(text) as any).goal.description).toBe('a"b \\ c');
  });

  test("sanitizeProjectId yields valid names", () => {
    expect(sanitizeProjectId("my repo!")).toBe("my repo");
    expect(sanitizeProjectId("__x")).toBe("x");
    expect(sanitizeProjectId("///")).toBe("project");
    expect(sanitizeProjectId("a".repeat(100)).length).toBe(64);
  });
});
