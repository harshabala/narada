import { spawnSync } from "node:child_process";
import * as fs from "node:fs";
import * as os from "node:os";
import * as path from "node:path";
import { ingestJsonl, parseFlags } from "../lib/ingest.ts";
import { PROJECT_NAME_RE } from "../lib/security.ts";
import { openStore } from "../lib/store.ts";

const HOOK_MARKER_START = "# >>> narada ingest >>>";
const HOOK_MARKER_END = "# <<< narada ingest <<<";

function shellSingleQuote(value: string): string {
  return `'${value.replace(/'/g, `'\\''`)}'`;
}

export function ingestHookBody(bin: string): string {
  const q = shellSingleQuote(bin);
  return `${HOOK_MARKER_START}
P="$(git config --local --get narada.project 2>/dev/null)"
if [ -n "$P" ] && [ -x ${q} ] && [ -f .narada/events.jsonl ]; then
  env -u GIT_INDEX_FILE -u GIT_DIR -u GIT_WORK_TREE -u GIT_PREFIX -u GIT_COMMON_DIR \\
    -u GIT_OBJECT_DIRECTORY -u GIT_ALTERNATE_OBJECT_DIRECTORIES \\
    ${q} ingest >/dev/null 2>&1 || true
fi
true
${HOOK_MARKER_END}
`;
}

function installHookScript(hookPath: string, body: string): void {
  const existing = fs.existsSync(hookPath) ? fs.readFileSync(hookPath, "utf-8") : "";
  const start = existing.indexOf(HOOK_MARKER_START);
  const end = existing.indexOf(HOOK_MARKER_END);
  if (start !== -1 && end !== -1) {
    fs.writeFileSync(hookPath, `${existing.slice(0, start)}${body}${existing.slice(end + HOOK_MARKER_END.length)}`, { mode: 0o755 });
  } else {
    const shebang = existing.startsWith("#!") ? "" : "#!/bin/sh\n";
    const sep = existing.length > 0 && !existing.endsWith("\n") ? "\n" : "";
    fs.writeFileSync(hookPath, `${existing}${sep}${shebang}${body}`, { mode: 0o755 });
  }
  fs.chmodSync(hookPath, 0o755);
}

export function installIngestHooks(repo: string, bin: string = path.join(os.homedir(), ".local/bin/narada")): string[] {
  const res = spawnSync("git", ["-C", repo, "rev-parse", "--git-path", "hooks"], { encoding: "utf-8" });
  if (res.status !== 0) throw new Error(`"${repo}" is not a git repository.`);
  const husky = path.join(repo, ".husky");
  const dir = fs.existsSync(husky) ? husky : path.resolve(repo, res.stdout.trim());
  fs.mkdirSync(dir, { recursive: true });
  const installed: string[] = [];
  for (const name of ["post-merge", "post-checkout"]) {
    installHookScript(path.join(dir, name), ingestHookBody(bin));
    installed.push(path.join(dir, name));
  }
  return installed;
}

function readProject(repo: string): string {
  const res = spawnSync("git", ["-C", repo, "config", "--local", "--get", "narada.project"], { encoding: "utf-8" });
  const name = res.status === 0 ? res.stdout.trim() : "";
  if (!name) throw new Error(`No Narada project recorded for ${repo}. Run \`narada adopt\` or \`git config --local narada.project <name>\`.`);
  if (!PROJECT_NAME_RE.test(name)) throw new Error(`The recorded narada.project value is not a valid project name.`);
  return name;
}

function runOnce(repo: string, file: string, project: string): void {
  if (!fs.existsSync(file)) {
    console.log(`no events file at ${file}`);
    return;
  }
  const r = ingestJsonl(file, { store: openStore(), expectProject: project, repoRoot: repo });
  console.log(`read ${r.read}, inserted ${r.inserted}, deduped ${r.deduped}, rejected ${r.rejected.length}`);
  for (const rej of r.rejected.slice(0, 20)) console.error(`  line ${rej.line}: ${rej.reason}`);
}

async function run(args: string[]): Promise<void> {
  const { flags } = parseFlags(args);
  const repo = fs.realpathSync(path.resolve(flags.repo || process.cwd()));
  const file = path.resolve(repo, flags.file || ".narada/events.jsonl");
  if (flags["install-hook"]) {
    for (const h of installIngestHooks(repo)) console.log(`installed ${h}`);
    return;
  }
  const project = readProject(repo);
  runOnce(repo, file, project);
  if (!flags.watch) return;
  console.log(`watching ${file}`);
  let timer: ReturnType<typeof setTimeout> | undefined;
  const dir = path.dirname(file);
  fs.mkdirSync(dir, { recursive: true });
  fs.watch(dir, (_evt, name) => {
    if (name && name !== path.basename(file)) return;
    clearTimeout(timer);
    timer = setTimeout(() => {
      try {
        runOnce(repo, file, project);
      } catch (err: any) {
        console.error(`narada: ${err.message || err}`);
      }
    }, 300);
  });
  await new Promise(() => {});
}

export const command = {
  name: "ingest",
  help: "narada ingest [--repo <root>] [--file <path>] [--watch] [--install-hook]   Ingest .narada/events.jsonl into the local event log",
  run,
};
