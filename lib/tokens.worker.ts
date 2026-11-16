import { baseline, loadAliases, scanSessions } from "./tokens.ts";

declare var self: Worker;
self.postMessage(baseline(scanSessions(undefined, loadAliases())));
