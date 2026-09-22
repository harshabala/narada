#!/usr/bin/env bash
set -euo pipefail

ROOT="$(cd "$(dirname "$0")/.." && pwd)"
BIN_DIR="${HOME}/.local/bin"
mkdir -p "$BIN_DIR"

ln -sfn "$ROOT/cli.ts" "$BIN_DIR/narada"
chmod +x "$ROOT/cli.ts" "$ROOT/run.sh" "$ROOT/scripts/build-app.sh"

# Real file, never a symlink — writing through a symlink would clobber cli.ts.
rm -f "$BIN_DIR/obsidian-pm"
cat > "$BIN_DIR/obsidian-pm" <<EOF
#!/usr/bin/env bash
echo "obsidian-pm is now narada; forwarding this once." >&2
exec "$BIN_DIR/narada" "\$@"
EOF
chmod +x "$BIN_DIR/obsidian-pm"

"$ROOT/scripts/build-app.sh"

echo
echo "CLI: $BIN_DIR/narada"
echo "Shim: $BIN_DIR/obsidian-pm → narada"
echo "App:  $HOME/Applications/Narada.app"
echo
echo "If Claude Code still lists mcpServers.obsidian-pm, change the key to narada"
echo "and point command at: $ROOT/run.sh"
