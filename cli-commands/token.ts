import * as fs from "node:fs";
import { rotateToken } from "../lib/rotate.ts";
import { getBridgeToken, prevTokenPath, readPrevToken, tokenPath } from "../lib/security.ts";

function flag(args: string[], name: string): string | undefined {
  const i = args.findIndex((a) => a === `--${name}` || a.startsWith(`--${name}=`));
  if (i < 0) return undefined;
  const a = args[i]!;
  return a.includes("=") ? a.slice(a.indexOf("=") + 1) : (args[i + 1] && !args[i + 1]!.startsWith("--") ? args[i + 1] : "true");
}

export const command = {
  name: "token",
  help: "narada token rotate [--grace <sec>] | show [--reveal]   Rotate the bridge token (old one valid for a 120s grace) / show its path",
  run(args: string[]): void {
    const sub = args[0];
    if (sub === "rotate") {
      const g = flag(args, "grace");
      const graceMs = g === undefined ? undefined : Number(g) * 1000;
      if (graceMs !== undefined && (!Number.isFinite(graceMs) || graceMs < 0 || graceMs > 3_600_000)) {
        throw new Error("--grace must be a number of seconds between 0 and 3600");
      }
      const r = rotateToken({ graceMs });
      console.log(`Rotated bridge token: ${r.path}`);
      if (r.graceUntil) {
        console.log(`Previous token stays valid until ${new Date(r.graceUntil).toISOString()} (${r.prevPath}).`);
      } else {
        console.log("No grace window: the previous token is invalid immediately.");
      }
      console.log("A running bridge and the menubar app pick the new token up without a restart. Re-run any `claude mcp add` that embedded the old token.");
      return;
    }
    if (sub === "show") {
      console.log(tokenPath());
      const prev = readPrevToken();
      if (prev && prev.expiresAt > Date.now()) console.log(`previous token valid until ${new Date(prev.expiresAt).toISOString()} (${prevTokenPath()})`);
      if (args.includes("--reveal")) console.log(getBridgeToken());
      else if (!fs.existsSync(tokenPath())) console.log("(no token yet; start the bridge or run `narada token rotate`)");
      else console.log("(pass --reveal to print the token)");
      return;
    }
    throw new Error("Usage: narada token rotate [--grace <seconds>] | narada token show [--reveal]");
  },
};
