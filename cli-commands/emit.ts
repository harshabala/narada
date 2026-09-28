import { createHash, randomUUID } from "node:crypto";
import * as fs from "node:fs";
import * as path from "node:path";
import { parseFlags, serializeEvent, validateEvent } from "../lib/ingest.ts";
import { PROJECT_NAME_RE } from "../lib/security.ts";

const USAGE =
  "narada emit <project> --type <type> --summary <text> --actor <name> [--file .narada/events.jsonl] [--payload <json>] [--event-id <id>]";

function defaultEventId(type: string, summary: string): string {
  const run = process.env.GITHUB_RUN_ID;
  if (!run) return randomUUID();
  const attempt = process.env.GITHUB_RUN_ATTEMPT || "1";
  return `gh-${run}-${attempt}-${type}-${createHash("sha256").update(summary).digest("hex").slice(0, 12)}`;
}

export function emit(args: string[]): string {
  const { positional, flags } = parseFlags(args);
  const project = positional[0];
  if (!project || !PROJECT_NAME_RE.test(project)) throw new Error(`Invalid or missing project name. Usage: ${USAGE}`);
  const { type, summary, actor } = flags;
  if (!type || summary === undefined || !actor) throw new Error(`--type, --summary and --actor are required. Usage: ${USAGE}`);
  let payload: unknown;
  if (flags.payload !== undefined) {
    try {
      payload = JSON.parse(flags.payload);
    } catch {
      throw new Error("--payload must be valid JSON");
    }
  }
  const event = {
    client_event_id: flags["event-id"] || defaultEventId(type, summary),
    ts: new Date().toISOString(),
    project,
    actor,
    type,
    summary,
    ...(payload === undefined ? {} : { payload }),
  };
  const bad = validateEvent(event);
  if (typeof bad === "string") throw new Error(`Refusing to write event: ${bad}`);
  const line = serializeEvent(event);
  const file = path.resolve(flags.file || ".narada/events.jsonl");
  fs.mkdirSync(path.dirname(file), { recursive: true });
  const fd = fs.openSync(file, fs.constants.O_WRONLY | fs.constants.O_APPEND | fs.constants.O_CREAT, 0o644);
  try {
    fs.writeSync(fd, line);
  } finally {
    fs.closeSync(fd);
  }
  return file;
}

export const command = {
  name: "emit",
  help: "narada emit <project> --type <t> --summary <s> --actor <a> [--file <path>] [--payload <json>] [--event-id <id>]   Append one event to a repo-local JSONL file (no database needed)",
  run(args: string[]) {
    console.log(`appended to ${emit(args)}`);
  },
};
