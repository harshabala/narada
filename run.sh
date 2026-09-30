#!/bin/bash
ROOT="$(cd "$(dirname "$0")" && pwd)"
BUN="${NARADA_BUN_BIN:-$(command -v bun || echo "$HOME/.bun/bin/bun")}"
exec "$BUN" run "$ROOT/server.ts"
