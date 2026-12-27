#!/usr/bin/env bun
import * as fs from "node:fs";
import * as path from "node:path";
import ts from "typescript";

/**
 * §9 Rule 5 CI Check: Dead Exports Guard
 *
 * Verifies that top-level exports in `lib/*.ts` are wired into real runtime
 * entry points (CLI commands, HTTP bridge routes, MCP server, daemon, or other
 * lib modules), preventing orphaned exports that are only referenced in tests
 * (like the earlier unwired `migrateLegacyVaultIfNeeded`).
 */

// Allowlist for known test hooks, test doubles, and low-level internal primitives
// that are exported specifically for unit testing or pending feature wiring.
const ALLOWED_TEST_OR_INTERNAL_EXPORTS = new Set([
  // lib/executor.ts
  "FakeExecutor",
  "FakeMode",

  // lib/project.ts
  "PROJECT_TOML",
  "validateProjectToml",
  "parseProjectToml",
  "serializeProjectToml",
  "writeProjectToml",
  "SupervisorConfig",

  // lib/daemon.ts
  "LAUNCH_AGENT_LABEL",
  "SYSTEMD_UNIT_NAME",
  "DaemonPaths",
  "DaemonStateFile",
  "DaemonInstallResult",
  "DaemonStatus",
  "resolveDaemonPaths",
  "renderLaunchAgentPlist",
  "renderSystemdUnit",
  "readDaemonPid",
  "isPidAlive",
  "LaunchctlExecutor",
  "LsofExecutor",

  // lib/rotate.ts
  "rotateHumanToken",
  "RotateResult",

  // lib/projection.ts
  "FEED_MARKER",
  "ARCHIVE_HEADING",
  "TIMELINE_INTRO",
  "projectionTestHooks",
  "renderDashboard",
  "withMarker",
  "renderHandoff",
  "renderIssues",
  "renderTimeline",
  "renderPrd",
  "oneLine",
  "Entry",
  "RenderedProject",

  // lib/scheduler.ts
  "runSchedulerTick",
  "SupervisorRowResult",
  "SchedulerTickResult",
  "SchedulerOptions",

  // lib/vault.ts
  "ARCHIVE_DIR_NAME",
  "LOCK_FILE",
  "SNAPSHOT_MAX_EDGE",
  "STALE_HANDOFF_HOURS",
  "VALID_STATUSES",
  "ProjectSummary",
  "AdoptResult",
  "DoctorCheck",
  "hoursSince",
  "isStaleHandoff",
  "ensureVaultGit",
  "vaultAutoCommit",
  "vaultAutoCommitForFile",
  "getArchiveDir",
  "readField",
  "patchField",
  "dashboardTemplate",
  "lanIPv4",
  "assertLocalhostBind",

  // lib/security.ts
  "loadOrCreateToken",
  "getHumanToken",
  "tokenFingerprint",
  "guardRequest",
  "guardHumanRequest",
  "PrevToken",
  "TokenVerifierPaths",
  "RateLimitConfig",
  "GuardOptions",

  // lib/tools.ts
  "APPROVAL_TOOLS",
  "TOOLS",
  "ALL_TOOLS",
  "errorText",
  "ToolAnnotations",
  "ToolDefinition",

  // lib/connect.ts
  "AGENTS",
  "configPathForAgent",
  "parseClaudeMcpList",
  "inspectAgentRegistration",
  "readLastMcpCalls",
  "isAgentAuthenticated",
  "defaultWhich", // exported for its launchd bare-PATH regression test
  "checkAuth",
  "extractJsonFromOutput",
  "AuthStatus",
  "AgentId",
  "RegistrationState",
  "ConnectAction",
  "SpawnResult",
  "SpawnFn",
  "ConnectOptions",
  "AgentPlan",
  "ConnectResult",
  "AgentStatus",
  "ConnectStatusResult",

  // lib/setup.ts
  "SetupMode",
  "McpAgentSetupResult",
  "SetupChecklistItem",
  "SetupChecklistReport",
  "SetupOptions",
  "createUnifiedDiff",
  "createBackupPath",
  "writeAtomic0600",
  "findLatestBackup",
  "restoreLatestBackup",
  "resolveHookSettingsPath",

  // lib/paths.ts
  "resolveObsidianVault",
  "VaultSource",

  // lib/importer.ts
  "parseDashboard",
  "parseDashboardFeed",
  "parseHandoffFile",
  "parseTimeline",
  "importProjectHistory",
  "DashEntry",
  "ParsedFeedEntry",
  "HandoffBlock",
  "TimelineEntry",
  "ImportResult",

  // lib/config.ts
  "VALID_PROJECTIONS",
  "LEGACY_ICLOUD_DOC_REL",
  "LEGACY_PROJECTS_DIR_NAME",
  "validateConfig",
  "serializeConfig",
  "NaradaConfig",

  // lib/audit.ts
  "DEFAULT_AUDIT_MAX_BYTES",
  "AuditEntry",

  // lib/hooks.ts
  "SESSION_START_STATE_REL",
  "buildSessionPacket",
  "runSessionStart",
  "runSessionEnd",
  "buildPostCommitHook",
  "buildPrePushHook",
  "postCommitHookBody",
  "prePushHookBody",
  "HOOK_MARKER_START",
  "HOOK_MARKER_END",
  "SessionStartState",
  "ResolvedHookProject",
  "SessionStartOptions",
  "SessionEndOptions",
  "InstallSessionHooksOptions",
  "ClaudeHookSettingsStatus",

  // lib/ingest.ts
  "MAX_LINE_BYTES",
  "MAX_FILE_BYTES",
  "ValidEvent",
  "IngestResult",

  // lib/store.ts
  "closeStore",
  "AppendHook",
  "ProjectRow",

  // lib/approvals.ts
  "requestApproval",
  "resolveApproval",
  "getApproval",
  "listApprovals",

  // lib/packet.ts
  "PacketInput",

  // lib/supervisor.ts
  "TickDeps",

  // lib/web-console.ts
  "WebConsoleOptions",

  // lib/assignments.ts
  "INSTRUCTIONS_BUDGET_TOKENS",
  "AssignmentSpec",
  "RosterEntry",
  "agentKey",
  "normalizeSpec",
  "getAssignment",

  // lib/tokens.ts
  "TokenAgent",
  "SessionTokens",
  "projectFromCwd",
  "ProjectSource",
  "Aliases",
  "resolveProject",
  "parseClaudeSession",
  "parseCodexSession",
  "parseAntigravitySession",
  "loadAntigravityWorkspaces",
  "parseGrokSession",

  // lib/brief.ts
  "BriefInputs",
  "buildBrief",
  "layoutNotes",
  "gatherBriefInputs",

  // lib/ownerview.ts
  "OwnerView",

  // lib/route.ts
  "RouteSuggestion",

  // lib/learnings.ts
  "Learning",
  "labeledLines",
  "decisionLines",

  // lib/connect.ts
  "defaultWhich",

  // lib/references.ts
  "missingBinaryMessage",
  "firecrawlSpawnEnv",
  "acceptFetchResult",
  "storeReference",
  "readReference",

  // lib/paths.ts
  "DEFAULT_BRIDGE_PROBE_MS",
  "ProbeBridgeOpts",
  "BridgeProbe",

  // lib/capacity.ts
  "CapacityRow",
  "recordClaudeStatus",

  // lib/agentsview.ts
  "AvSession",
  "agentsviewStatus",
  "agentsviewSessions",

  // lib/otel.ts (local OTLP receiver types/constants/helpers exported for unit tests)
  "DEFAULT_OTEL_PORT",
  "OTEL_MAX_BODY_BYTES",
  "OTEL_RETENTION_DAYS",
  "ALLOWED_OTEL_EVENTS",
  "ModelCallRow",
  "ingestOtlpLogs",
  "ingestOtlpTraces",
  "pruneOldModelCalls",
  "isLoopbackHost",
  "handleOtlpRequest",
  "OtelServerState",

  // lib/live.ts (in-memory live event hub types/constants/helpers exported for unit tests)
  "LIVE_MAX_EVENTS_PER_SESSION",
  "LIVE_SESSION_TTL_MS",
  "LIVE_TARGET_MAX_CHARS",
  "LIVE_TEXT_MAX_CHARS",
  "LIVE_AGENTS",
  "LiveAgent",
  "LIVE_KINDS",
  "LiveKind",
  "LivePlanState",
  "LivePlanItem",
  "LivePlan",
  "LiveEvent",
  "LiveSessionSnapshot",
  "normalizeLiveEvent",
  "LiveEventHub",

  // lib/recipe-runs.ts (recipe_runs types/helpers exported for unit tests)
  "RecipeMatch",
  "RecipeOutcome",
  "RecipeRunRow",
  "RecipeStats",
  "getRecipeRun",
  "updateRecipeRun",

  // lib/cache-summary.ts (cache summary types/helpers exported for unit tests)
  "DailyActivityBucket",
  "AgentCacheRow",
  "CacheSummary",
  "RecipeSummary",
  "buildCacheSummary",
]);

// 1. Collect all non-test TypeScript source files (potential consumers)
const nonTestFiles: string[] = [];
function findSources(dir: string) {
  for (const ent of fs.readdirSync(dir, { withFileTypes: true })) {
    if (ent.name === "node_modules" || ent.name === ".git" || ent.name === "menubar" || ent.name === "dist") continue;
    const full = path.join(dir, ent.name);
    if (ent.isDirectory()) {
      findSources(full);
    } else if (
      (ent.name.endsWith(".ts") || ent.name.endsWith(".js")) &&
      !ent.name.includes(".test.") &&
      !ent.name.endsWith(".smoke.ts") &&
      !ent.name.endsWith(".testutil.ts") &&
      !full.startsWith("scripts/")
    ) {
      nonTestFiles.push(full);
    }
  }
}
findSources(".");

const nonTestTexts = nonTestFiles.map((f) => ({
  file: f,
  text: fs.readFileSync(f, "utf-8"),
}));

// 2. Discover all lib/*.ts files to scan
const libFiles = fs
  .readdirSync("lib")
  .filter((f) => f.endsWith(".ts") && !f.includes(".test.") && !f.endsWith(".smoke.ts") && !f.includes("testutil"))
  .map((f) => path.join("lib", f));

function hasExportModifier(node: ts.Node): boolean {
  return !!(ts.getCombinedModifierFlags(node as ts.Declaration) & ts.ModifierFlags.Export);
}

const deadExports: Array<{ file: string; symbol: string }> = [];

for (const libFile of libFiles) {
  const content = fs.readFileSync(libFile, "utf-8");
  const sf = ts.createSourceFile(libFile, content, ts.ScriptTarget.Latest, true);

  const fileExports: string[] = [];

  ts.forEachChild(sf, (node) => {
    if (ts.isFunctionDeclaration(node) && node.name && hasExportModifier(node)) {
      fileExports.push(node.name.text);
    } else if (ts.isVariableStatement(node) && hasExportModifier(node)) {
      for (const decl of node.declarationList.declarations) {
        if (ts.isIdentifier(decl.name)) fileExports.push(decl.name.text);
      }
    } else if (ts.isClassDeclaration(node) && node.name && hasExportModifier(node)) {
      fileExports.push(node.name.text);
    } else if (ts.isTypeAliasDeclaration(node) && hasExportModifier(node)) {
      fileExports.push(node.name.text);
    } else if (ts.isInterfaceDeclaration(node) && hasExportModifier(node)) {
      fileExports.push(node.name.text);
    } else if (ts.isExportDeclaration(node) && node.exportClause && ts.isNamedExports(node.exportClause)) {
      for (const elem of node.exportClause.elements) {
        fileExports.push(elem.name.text);
      }
    }
  });

  for (const sym of fileExports) {
    if (ALLOWED_TEST_OR_INTERNAL_EXPORTS.has(sym)) continue;

    // Check if referenced in any other non-test file
    const isReferenced = nonTestTexts.some(
      ({ file, text }) => file !== libFile && new RegExp(`\\b${sym}\\b`).test(text),
    );

    if (!isReferenced) {
      deadExports.push({ file: libFile, symbol: sym });
    }
  }
}

if (deadExports.length > 0) {
  console.error(`\x1b[31m[dead-exports] Found ${deadExports.length} unwired export(s) in lib/:\x1b[0m\n`);
  for (const d of deadExports) {
    console.error(`  ${d.file}: "${d.symbol}" is not imported by any non-test file (cli.ts, http-server.ts, cli-commands/*, lib/*)`);
  }
  console.error("\nEvery exported function must be wired into a shipped entry point or explicitly listed in the allowlist.");
  process.exit(1);
}

console.log("\x1b[32m✓ dead-exports: All lib exports are wired into non-test entry points.\x1b[0m");
process.exit(0);
