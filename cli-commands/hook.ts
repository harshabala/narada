import {
  installRepoSessionHooks,
  resolveHookProject,
  sessionEnd,
  sessionStart,
  type SessionEndResult,
  type SessionStartResult,
} from "../lib/hooks.ts";

function parseHookArgs(rawArgs: string[]): { subcommand: string | undefined; positional: string[]; flags: Record<string, string> } {
  const positional: string[] = [];
  const flags: Record<string, string> = {};

  for (let i = 0; i < rawArgs.length; i++) {
    const arg = rawArgs[i]!;
    if (arg === "--") {
      positional.push(...rawArgs.slice(i + 1));
      break;
    }
    if (arg.startsWith("--")) {
      const eqIdx = arg.indexOf("=");
      if (eqIdx !== -1) {
        const key = arg.slice(2, eqIdx).toLowerCase().replace(/_/g, "-");
        flags[key] = arg.slice(eqIdx + 1);
      } else {
        const key = arg.slice(2).toLowerCase().replace(/_/g, "-");
        if (
          key === "json" ||
          key === "log-start" ||
          key === "run-goal"
        ) {
          flags[key] = "true";
        } else if (i + 1 < rawArgs.length && !rawArgs[i + 1]!.startsWith("--")) {
          flags[key] = rawArgs[i + 1]!;
          i++;
        } else {
          flags[key] = "true";
        }
      }
    } else {
      positional.push(arg);
    }
  }

  return {
    subcommand: positional[0],
    positional: positional.slice(1),
    flags,
  };
}

export async function hookMain(rawArgs: string[]): Promise<SessionStartResult | SessionEndResult | void> {
  const { subcommand, positional, flags } = parseHookArgs(rawArgs);

  if (subcommand === "session-start") {
    const res = sessionStart({
      project: flags["project"] || positional[0],
      repo: flags["repo"] || flags["root"],
      agent: flags["agent"],
      json: flags["json"] === "true",
      format: flags["format"],
      logStart: flags["log-start"] === "true",
      maxEvents: flags["max-events"] ? Number(flags["max-events"]) : undefined,
      maxLines: flags["max-lines"] ? Number(flags["max-lines"]) : undefined,
    });
    if (res.output) {
      console.log(res.output);
    }
    return res;
  }

  if (subcommand === "session-end") {
    const res = sessionEnd({
      project: flags["project"] || positional[0],
      repo: flags["repo"] || flags["root"],
      agent: flags["agent"],
      toAgent: flags["to"] || flags["to-agent"],
      runGoal: flags["run-goal"] === "true",
      goalTimeoutMs: flags["goal-timeout-ms"] ? Number(flags["goal-timeout-ms"]) : undefined,
    });
    if (flags["json"] === "true" && !res.skipped) {
      console.log(JSON.stringify(res));
    }
    return res;
  }

  if (subcommand === "install") {
    const repoPath = flags["repo"] || flags["root"] || positional[0] || process.cwd();
    const explicitProject = flags["project"] || positional[1];
    const scope = flags["scope"] === "global" ? "global" : "repo";
    let project = explicitProject;
    if (!project && scope !== "global") {
      const resolved = resolveHookProject({ project: explicitProject, repo: repoPath });
      project = resolved.project ?? undefined;
      if (!project) {
        throw new Error("Usage: narada hook install [--repo <dir>] --project <name> [--scope repo|global]");
      }
    }
    const settingsFile = flags["settings-file"] === "settings.json" ? "settings.json" : "settings.local.json";
    const res = installRepoSessionHooks(repoPath, project, {
      scope,
      settingsFile,
    });
    console.log(`${res.action}: ${res.settingsPath} (${res.hooksRegistered.join(", ")}) [scope: ${res.scope}]`);
    return;
  }

  if (process.env.NARADA_DEBUG === "1") {
    console.error("Usage: narada hook <session-start|session-end|install> [--project <name>] [--repo <dir>] [--json] [--log-start] [--run-goal]");
  }
}

export const command = {
  name: "hook",
  help: "narada hook <session-start|session-end|install> [--project <name>] [--repo <dir>] [--json] [--log-start] [--run-goal]",
  async run(args: string[]): Promise<void> {
    await hookMain(args);
  },
};
