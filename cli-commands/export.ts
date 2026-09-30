import * as fs from "node:fs";
import * as path from "node:path";
import { configPath, loadConfig, writeConfig } from "../lib/config.ts";
import { expandHome } from "../lib/project.ts";
import { ISSUES_FILE, knownProjects, projectToVault, renderProject } from "../lib/projection.ts";
import { openStore, type Store } from "../lib/store.ts";
import { DASHBOARD_FILE, HANDOFF_FILE, PRD_FILE, PROJECTS_DIR_NAME, TIMELINE_FILE } from "../lib/vault.ts";

export interface ExportFilePlan {
  file: string;
  targetPath: string;
  action: "create" | "update" | "unchanged";
  oldLines: number;
  newLines: number;
}

export interface ExportProjectPlan {
  project: string;
  projectDir: string;
  files: ExportFilePlan[];
}

export interface ExportLinkResult {
  folder: string;
  dryRun: boolean;
  applied: boolean;
  isObsidian: boolean;
  configPath: string;
  projects: ExportProjectPlan[];
  written: Record<string, string[]>;
}

function lineCount(text: string): number {
  if (!text) return 0;
  return text.split(/\r?\n/).length;
}

function buildProjectPlan(store: Store, project: string, folder: string): ExportProjectPlan {
  const projectDir = path.join(folder, PROJECTS_DIR_NAME, project);
  const rendered = renderProject(store, project, { vaultPath: folder });
  const candidates: [string, string | null, boolean][] = [
    [PRD_FILE, rendered.prd, true],
    [DASHBOARD_FILE, rendered.dashboard, false],
    [HANDOFF_FILE, rendered.handoff, false],
    [TIMELINE_FILE, rendered.timeline, false],
    [ISSUES_FILE, rendered.issues, false],
  ];
  const files: ExportFilePlan[] = [];
  for (const [file, content, preserveIfExisting] of candidates) {
    if (content === null) continue;
    const targetPath = path.join(projectDir, file);
    const exists = fs.existsSync(targetPath);
    if (!exists) {
      files.push({
        file,
        targetPath,
        action: "create",
        oldLines: 0,
        newLines: lineCount(content),
      });
      continue;
    }
    const existingContent = fs.readFileSync(targetPath, "utf-8");
    if (preserveIfExisting || existingContent === content) {
      files.push({
        file,
        targetPath,
        action: "unchanged",
        oldLines: lineCount(existingContent),
        newLines: lineCount(existingContent),
      });
    } else {
      files.push({
        file,
        targetPath,
        action: "update",
        oldLines: lineCount(existingContent),
        newLines: lineCount(content),
      });
    }
  }
  return { project, projectDir, files };
}

export function runExportLink(opts: {
  folder: string;
  yes?: boolean;
  dryRun?: boolean;
  store?: Store;
  env?: NodeJS.ProcessEnv;
}): ExportLinkResult {
  const env = opts.env ?? process.env;
  const folder = path.resolve(expandHome(opts.folder));
  const apply = Boolean(opts.yes) && !opts.dryRun;
  const dryRun = !apply;
  const store = opts.store ?? openStore();
  const isObsidian = fs.existsSync(path.join(folder, ".obsidian"));
  const cfgPath = configPath(env);
  const names = knownProjects(store);
  const projects = names.map((p) => buildProjectPlan(store, p, folder));
  const written: Record<string, string[]> = {};

  if (apply) {
    fs.mkdirSync(path.join(folder, PROJECTS_DIR_NAME), { recursive: true });
    const cfg = loadConfig(env);
    cfg.export_dir = folder;
    if (isObsidian) {
      cfg.obsidian_vault = folder;
    }
    writeConfig(cfg, env);
    for (const p of names) {
      const res = projectToVault(store, p, folder);
      written[p] = res.written;
    }
  }

  return {
    folder,
    dryRun,
    applied: apply,
    isObsidian,
    configPath: cfgPath,
    projects,
    written,
  };
}

export function runExportUnlinkObsidian(opts: {
  yes?: boolean;
  dryRun?: boolean;
  env?: NodeJS.ProcessEnv;
}): { configPath: string; removed: boolean; previousVault?: string; dryRun: boolean } {
  const env = opts.env ?? process.env;
  const cfgPath = configPath(env);
  const cfg = loadConfig(env);
  const previousVault = cfg.obsidian_vault;
  const dryRun = !opts.yes || Boolean(opts.dryRun);

  if (!previousVault) {
    return { configPath: cfgPath, removed: false, dryRun };
  }

  if (!dryRun) {
    delete cfg.obsidian_vault;
    writeConfig(cfg, env);
    return { configPath: cfgPath, removed: true, previousVault, dryRun: false };
  }

  return { configPath: cfgPath, removed: false, previousVault, dryRun: true };
}

export const command = {
  name: "export",
  help: "narada export link <folder> [--dry-run] [--yes]        Link an export folder (or Obsidian vault)\n  narada export unlink-obsidian [--dry-run] [--yes]    Remove obsidian_vault from config.toml",
  run(args: string[]): ExportLinkResult | { configPath: string; removed: boolean; previousVault?: string; dryRun: boolean } {
    let yes = false;
    let dryRun = false;
    const positional: string[] = [];

    for (let i = 0; i < args.length; i++) {
      const a = args[i]!;
      if (a === "--yes" || a === "-y") yes = true;
      else if (a === "--dry-run") dryRun = true;
      else if (!a.startsWith("--")) positional.push(a);
    }

    const sub = positional[0];
    if (sub === "unlink-obsidian" || sub === "unlink") {
      const res = runExportUnlinkObsidian({ yes, dryRun });
      if (res.dryRun) {
        if (!res.previousVault) {
          console.log(`Config (${res.configPath}) has no obsidian_vault configured.`);
        } else {
          console.log(`Dry run: would remove obsidian_vault = "${res.previousVault}" from ${res.configPath}`);
          console.log("Run with --yes to update config.toml.");
        }
      } else {
        if (res.removed) {
          console.log(`Unlinked Obsidian vault "${res.previousVault}" from ${res.configPath}.`);
        } else {
          console.log(`No obsidian_vault was configured in ${res.configPath}.`);
        }
      }
      return res;
    }

    const folderArg = sub === "link" ? positional[1] : sub;
    if (!folderArg || (sub !== "link" && positional.length > 1)) {
      throw new Error("Usage: narada export link <folder> [--dry-run] [--yes] or narada export unlink-obsidian [--yes]");
    }

    const res = runExportLink({ folder: folderArg, yes, dryRun });
    if (res.dryRun) {
      console.log(`Dry run: linking export folder ${res.folder}`);
      console.log(`Config (${res.configPath}):`);
      console.log(`  + export_dir = "${res.folder}"`);
      if (res.isObsidian) {
        console.log(`  + obsidian_vault = "${res.folder}" (.obsidian detected)`);
      }
      console.log(`\nProjects in store (${res.projects.length}):`);
      if (res.projects.length === 0) {
        console.log("  (no projects in store)");
      }
      for (const p of res.projects) {
        console.log(`  ${p.project} -> ${p.projectDir}/`);
        for (const f of p.files) {
          const sym = f.action === "create" ? "+" : f.action === "update" ? "~" : "=";
          const detail =
            f.action === "create"
              ? `create (+${f.newLines} lines)`
              : f.action === "update"
                ? `update (-${f.oldLines}/+${f.newLines} lines)`
                : "unchanged";
          console.log(`    ${sym} ${f.file} (${detail})`);
        }
      }
      console.log("\nRun with --yes to update config.toml and project markdown files.");
    } else {
      console.log(`Linked export folder: ${res.folder}`);
      console.log(`Updated config: ${res.configPath}`);
      if (res.isObsidian) {
        console.log(`Detected .obsidian; set obsidian_vault = "${res.folder}"`);
      }
      for (const p of res.projects) {
        const files = res.written[p.project] ?? [];
        console.log(`  ${p.project}: ${files.length ? `wrote ${files.join(", ")}` : "up to date"}`);
      }
    }
    return res;
  },
};
