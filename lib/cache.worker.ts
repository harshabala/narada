import { loadAliases, scanSessions } from "./tokens.ts";

declare var self: Worker;
self.postMessage(scanSessions(undefined, loadAliases()));
