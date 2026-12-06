#!/usr/bin/env bun
import * as fs from "node:fs";
import * as path from "node:path";
import ts from "typescript";
import { TOOLS, listTools } from "../lib/tools.ts";
import { assertLocalhostBind } from "../lib/vault.ts";

/**
 * Executable structural & architectural invariant linter.
 * Replaces unstructured agent prose rules from CLAUDE.md, README.md, cli-commands/README.md,
 * docs/decisions/*, and docs/executors.md with deterministic CI checks.
 */

const ROOT = path.resolve(import.meta.dir, "..");
const violations: string[] = [];

const FORBIDDEN_PACKAGES = new Set([
  "express",
  "better-sqlite3",
  "ioredis",
  "pg",
  "postgres",
  "ws",
  "dotenv",
  "execa",
  "jest",
  "vitest",
  "webpack",
  "esbuild",
  "vite",
]);

function walkTsFiles(dir: string, out: string[] = []): string[] {
  if (!fs.existsSync(dir)) return out;
  for (const ent of fs.readdirSync(dir, { withFileTypes: true })) {
    if (ent.name === "node_modules" || ent.name === ".git" || ent.name === ".build" || ent.name === "menubar") continue;
    const full = path.join(dir, ent.name);
    if (ent.isDirectory()) walkTsFiles(full, out);
    else if (ent.isFile() && ent.name.endsWith(".ts")) out.push(full);
  }
  return out;
}

// 1. Package dependencies & runtime imports must use Bun built-ins instead of forbidden Node/npm packages
const pkg = JSON.parse(fs.readFileSync(path.join(ROOT, "package.json"), "utf8")) as {
  dependencies?: Record<string, string>;
  devDependencies?: Record<string, string>;
  peerDependencies?: Record<string, string>;
};
for (const section of ["dependencies", "devDependencies", "peerDependencies"] as const) {
  for (const dep of Object.keys(pkg[section] ?? {})) {
    if (FORBIDDEN_PACKAGES.has(dep)) {
      violations.push(`package.json (${section}): forbidden dependency "${dep}" (use Bun built-in)`);
    }
  }
}

const tsFiles = walkTsFiles(ROOT);
for (const file of tsFiles) {
  const rel = path.relative(ROOT, file);
  const src = fs.readFileSync(file, "utf8");
  const sf = ts.createSourceFile(rel, src, ts.ScriptTarget.Latest, true);
  ts.forEachChild(sf, (node) => {
    if (ts.isImportDeclaration(node) && ts.isStringLiteral(node.moduleSpecifier)) {
      const mod = node.moduleSpecifier.text;
      const pkgName = mod.startsWith("@") ? mod.split("/").slice(0, 2).join("/") : mod.split("/")[0]!;
      if (FORBIDDEN_PACKAGES.has(pkgName)) {
        violations.push(`${rel}: forbidden import "${mod}" (use Bun built-in)`);
      }
    }
  });
}

// 2. HTTP bridge must bind strictly to 127.0.0.1 and never 0.0.0.0 in runtime code
const httpServerPath = path.join(ROOT, "http-server.ts");
const httpServerSrc = fs.readFileSync(httpServerPath, "utf8");
try {
  assertLocalhostBind(httpServerSrc);
} catch (err: any) {
  violations.push(`http-server.ts: ${err.message || err}`);
}
for (const file of tsFiles) {
  const rel = path.relative(ROOT, file);
  if (rel.includes(".test.") || rel.startsWith("scripts/")) continue;
  const src = fs.readFileSync(file, "utf8");
  if (/["']0\.0\.0\.0["']/.test(src)) {
    violations.push(`${rel}: forbidden wildcard bind "0.0.0.0" (loopback 127.0.0.1 only)`);
  }
  if (/auth\.json|oauth_creds\.json/.test(src)) {
    violations.push(`${rel}: forbidden vendor credential file reference`);
  }
  if (rel !== "lib/references.ts" && /FIRECRAWL_API_KEY/.test(src)) {
    violations.push(`${rel}: FIRECRAWL_API_KEY must never be referenced outside lib/references.ts allowlist stripping`);
  }
}

// 3. Drop-in cli-commands/*.ts contract check: each exports command or commands with { name, help, run }
const cmdDir = path.join(ROOT, "cli-commands");
for (const file of fs.readdirSync(cmdDir).sort()) {
  if (!file.endsWith(".ts") || file.startsWith("_") || file.endsWith(".test.ts")) continue;
  const mod = await import(path.join(cmdDir, file));
  const cmds = Array.isArray(mod.commands) ? mod.commands : mod.command ? [mod.command] : [];
  if (cmds.length === 0) {
    violations.push(`cli-commands/${file}: must export \`command\` or \`commands\``);
    continue;
  }
  for (const c of cmds) {
    if (!c || typeof c.name !== "string" || !c.name.trim()) violations.push(`cli-commands/${file}: command missing non-empty name`);
    if (!c || typeof c.help !== "string" || !c.help.trim()) violations.push(`cli-commands/${file}: command "${c?.name}" missing help`);
    if (!c || typeof c.run !== "function") violations.push(`cli-commands/${file}: command "${c?.name}" missing run() function`);
  }
}

// 4. MCP tool registry contract check: schema validity, explicit annotations, stdioOnly transport boundary
const httpToolNames = new Set(listTools("http").map((t) => t.name));
for (const t of TOOLS) {
  if (!t.name || !t.title || !t.description) {
    violations.push(`lib/tools.ts: tool "${t.name}" missing name/title/description`);
  }
  if ((t.inputSchema as { type?: string }).type !== "object") {
    violations.push(`lib/tools.ts: tool "${t.name}" inputSchema.type must be "object"`);
  }
  for (const flag of ["readOnlyHint", "destructiveHint", "idempotentHint", "openWorldHint"] as const) {
    if (typeof t.annotations?.[flag] !== "boolean") {
      violations.push(`lib/tools.ts: tool "${t.name}" missing boolean annotations.${flag}`);
    }
  }
  if (t.stdioOnly && httpToolNames.has(t.name)) {
    violations.push(`lib/tools.ts: stdioOnly tool "${t.name}" must not be exposed on HTTP transport`);
  }
}
if (httpToolNames.has("adopt_project")) {
  violations.push(`lib/tools.ts: adopt_project must remain stdioOnly`);
}

if (violations.length > 0) {
  console.error(`\x1b[31m[lint-invariants] Found ${violations.length} violation(s):\x1b[0m\n`);
  for (const v of violations) console.error(`  - ${v}`);
  process.exit(1);
}

console.log(`\x1b[32m✓ lint-invariants: ${tsFiles.length} TS files, cli-commands, and ${TOOLS.length} MCP tools satisfy all invariants.\x1b[0m`);
