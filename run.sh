#!/bin/bash
ROOT="$(cd "$(dirname "$0")" && pwd)"
BUN="${HOME}/.bun/bin/bun"
if [[ ! -x "$BUN" ]]; then
  BUN="$(command -v bun)"
fi
exec "$BUN" run "$ROOT/server.ts"
