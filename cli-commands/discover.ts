import * as fs from "node:fs";
import * as os from "node:os";
import * as path from "node:path";
import { PROJECT_NAME_RE } from "../lib/security.ts";
import { expandHome, readProjectToml, sanitizeProjectId } from "../lib/project.ts";
import { openStore } from "../lib/store.ts";

const MARKERS = [".narada", "AGENTS.md", "CLAUDE.md"];

export interface Candidate {
  dir: string;
  id: string;
  markers: string[];
}

export function discoverRepos(root: string): Candidate[] {
  const out: Candidate[] = [];
  for (const entry of fs.readdirSync(root, { withFileTypes: true })) {
    if (!entry.isDirectory() || entry.name.startsWith(".")) continue;
    const dir = path.join(root, entry.name);
    if (!fs.existsSync(path.join(dir, ".git"))) continue;
    const markers = MARKERS.filter((m) => fs.existsSync(path.join(dir, m)));
    if (!markers.length) continue;
    let id = sanitizeProjectId(entry.name);
    try {
      const toml = readProjectToml(dir);
      if (toml && PROJECT_NAME_RE.test(toml.id)) id = toml.id;
    } catch {}
    out.push({ dir, id, markers });
  }
  return out.sort((a, b) => a.dir.localeCompare(b.dir));
}

export const command = {
  name: "discover",
  help: "narada discover [--root <dir>] [--add]                Find git repos with .narada/, AGENTS.md or CLAUDE.md (one level under root)",
  run(args: string[]): void {
    let root = os.homedir();
    let add = false;
    for (let i = 0; i < args.length; i++) {
      const a = args[i]!;
      if (a === "--add") add = true;
      else if (a === "--root") root = args[++i] ?? root;
      else if (a.startsWith("--root=")) root = a.slice(7);
    }
    root = path.resolve(expandHome(root));
    if (!fs.existsSync(root) || !fs.statSync(root).isDirectory()) throw new Error(`Root "${root}" is not a directory.`);
    const found = discoverRepos(root);
    if (!found.length) {
      console.log(`No candidate repos found one level under ${root} (looked for a git repo containing .narada/, AGENTS.md or CLAUDE.md).`);
      console.log(`Fix: cd into a repo and run \`narada init .\`, or point at another folder with \`narada discover --root <dir>\`.`);
      return;
    }
    const store = openStore();
    console.log(`Found ${found.length} candidate${found.length === 1 ? "" : "s"} under ${root}:\n`);
    for (const c of found) {
      const known = store.getProject(c.id);
      let note = "";
      if (add) {
        if (!known) {
          store.registerProject(c.id, c.dir);
          note = "  registered";
        } else if (known.rootPath !== c.dir) note = `  skipped (id "${c.id}" is registered at ${known.rootPath})`;
        else note = "  already registered";
      } else if (known) note = known.rootPath === c.dir ? "  registered" : `  id taken by ${known.rootPath}`;
      console.log(`  ${c.id}  ${c.dir}  [${c.markers.join(", ")}]${note}`);
    }
    if (!add) console.log("\nRun with --add to register these, then `narada adopt <path> <name>` to install hooks.");
  },
};
