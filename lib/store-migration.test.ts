import { expect, test } from "bun:test";
import { Database } from "bun:sqlite";
import * as fs from "node:fs";
import * as os from "node:os";
import * as path from "node:path";
import { Store } from "./store.ts";

const V1_SCHEMA = `
  CREATE TABLE meta (key TEXT PRIMARY KEY, value TEXT NOT NULL);
  CREATE TABLE events (id INTEGER PRIMARY KEY AUTOINCREMENT, ts TEXT NOT NULL, project TEXT NOT NULL, actor TEXT NOT NULL, type TEXT NOT NULL, summary TEXT NOT NULL DEFAULT '', payload TEXT NOT NULL DEFAULT '{}', client_event_id TEXT UNIQUE);
  CREATE INDEX events_project_id ON events (project, id);
  CREATE TABLE tasks (id TEXT PRIMARY KEY, project TEXT NOT NULL, title TEXT NOT NULL, status TEXT NOT NULL DEFAULT 'open', claim_id TEXT, claim_owner TEXT, claim_until TEXT, created_ts TEXT NOT NULL);
  CREATE UNIQUE INDEX tasks_claim_id ON tasks (claim_id) WHERE claim_id IS NOT NULL;
  CREATE INDEX tasks_project ON tasks (project);
  CREATE TABLE issues (id INTEGER PRIMARY KEY AUTOINCREMENT, project TEXT NOT NULL, severity TEXT NOT NULL, status TEXT NOT NULL DEFAULT 'open', title TEXT NOT NULL, evidence TEXT, created_ts TEXT NOT NULL);
  CREATE INDEX issues_project ON issues (project, status);
  INSERT INTO meta (key, value) VALUES ('schema_version', '1');
`;

test("a v1 database migrates in place to v3 and keeps its data", () => {
  const dir = fs.mkdtempSync(path.join(os.tmpdir(), "narada-mig-"));
  const file = path.join(dir, "narada.db");
  const old = new Database(file, { create: true });
  old.exec(V1_SCHEMA);
  old.query("INSERT INTO events (ts, project, actor, type, summary) VALUES ('2026-01-01T00:00:00.000Z', 'Old', 'Grok', 'progress', 'kept')").run();
  old.query("INSERT INTO tasks (id, project, title, created_ts) VALUES ('t_1', 'Old', 'task', '2026-01-01T00:00:00.000Z')").run();
  old.close();

  const store = new Store(file);
  expect(store.getMeta("schema_version")).toBe("3");
  expect(store.listEvents({ project: "Old" }).map((e) => e.summary)).toEqual(["kept"]);
  expect(store.listTasks("Old")).toHaveLength(1);
  expect(store.registerProject("Old", "/tmp/old")).toBe(true);
  expect(store.registerProject("Old", "/tmp/other")).toBe(false);
  expect(store.getProject("Old")?.rootPath).toBe("/tmp/old");
  expect(store.listProjects().map((p) => p.name)).toEqual(["Old"]);
  expect(
    store.db.query("SELECT name FROM sqlite_master WHERE type = 'table' AND name = 'approvals'").get(),
  ).toEqual({ name: "approvals" });
  expect(store.listApprovals({ project: "Old" })).toEqual([]);
  store.close();

  const again = new Store(file);
  expect(again.getMeta("schema_version")).toBe("3");
  again.close();
});

test("a fresh database starts at v3", () => {
  const dir = fs.mkdtempSync(path.join(os.tmpdir(), "narada-mig-"));
  const store = new Store(path.join(dir, "n.db"));
  expect(store.getMeta("schema_version")).toBe("3");
  expect(
    store.db.query("SELECT name FROM sqlite_master WHERE type = 'table' AND name = 'approvals'").get(),
  ).toEqual({ name: "approvals" });
  store.close();
});
