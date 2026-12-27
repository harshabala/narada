# Narada

**One local context layer for all your coding agents — Claude Code, Grok, and Antigravity.**  
Every session starts from a short, byte-stable project brief instead of re-reading the repo from scratch. Everything stays on your Mac (`~/.narada/narada.db`, `127.0.0.1:4040` bridge, optional `127.0.0.1:4318` OTLP receiver).

![Narada macOS Hub — Light mode with inline titlebar, pinned 9-tab workspace, and Live HUD](docs/screenshots/hero-light.png)

## Screenshots

| Surface | Preview | What it does |
|---|---|---|
| **Live HUD** | ![Live HUD dark mode](docs/screenshots/live-dark.jpg) | Real-time agent state, active plan, and Fog-of-War file map (RAM-only — prompt text is never stored). |
| **Digest** | ![Digest dark mode](docs/screenshots/digest-dark.jpg) | Calm 24h/7d cross-project summary, waiting approvals, stale handoffs, and embedded constellation map. |
| **Resonance Map** | ![Resonance Map dark mode](docs/screenshots/resonance-map-dark.jpg) | Visual map linking AI tools ↔ projects, active relays, stale `>48h` threads, and approval gates. |
| **Memory** | ![Memory dark mode](docs/screenshots/memory-dark.jpg) | Byte-stable 2,000-token project brief (`prefixId` / `briefId`), SHA-256 validated learnings, and local refs. |
| **Usage & OTel** | ![Usage dark mode](docs/screenshots/usage-dark.jpg) | First-edit token efficiency, 7-day cache-hit ratio, waste flags, and local `127.0.0.1:4318` OTLP calls. |
| **Settings & Doctor** | ![Settings and Observability Doctor dark mode](docs/screenshots/settings-doctor-dark.jpg) | Local sync health, bearer token controls, append-only audit log, and 8-check Observability Doctor. |

<p align="center">
  <img src="docs/screenshots/popover-light.jpg" alt="Narada menu bar popover" width="380" />
  <br />
  <sub>Menu bar popover (420×600) — glanceable active work, waiting gates, and quick dispatch.</sub>
</p>

## How It Works

```text
  Your Mac (100% local)
  ─────────────────────
  Git repo / docs ──► Narada SQLite Store (~/.narada/narada.db)
                              │
                ┌─────────────┼─────────────┐
                ▼             ▼             ▼
         Narada CLI     HTTP + SSE    MCP (stdio/HTTP)
          (narada)    127.0.0.1:4040   Claude / Grok / AG
                │             │
                └──────► Narada.app (Hub + Menu Bar)
                              │
               Optional OTLP (127.0.0.1:4318) · numbers only
```

1. **Register a project** (`narada adopt .`) — installs lightweight git and session hooks.
2. **Share one brief** — agents read a byte-stable 2,000-token brief instead of scanning the repo cold.
3. **Coordinate safely** — atomic task claims/leases prevent two agents from editing the same work, and approvals pause risky actions until you click **Approve**.
4. **Stay in the loop** — inspect live sessions, morning digest, resonance map, recipes, memory, and usage from `Narada.app` or the CLI.

## Install

```bash
bun install
./scripts/install.sh
```

This links `~/.local/bin/narada` and builds `~/Applications/Narada.app`.  
To rebuild just the macOS app later:

```bash
./scripts/build-app.sh
```

## Quick Examples

```bash
# Start tracking an existing repo
narada adopt ~/code/my-app my-app

# Inspect the shared brief and token baseline
narada context my-app
narada tokens

# Coordinate tasks with atomic leases
narada task add my-app "fix tab focus ring"
narada claim my-app t_xxxxxxxx --agent claude-code --ttl 900
narada unclaim <claim-id> --done

# Log progress, hand off, or check what needs your attention
narada progress my-app --status in_progress --agent "Claude Code" --summary "Wired Phase 2 routes"
narada handoff my-app --to "Grok" --from "Claude Code" --summary "Run final verification"
narada attention
narada doctor
```

## Connect via MCP

```bash
# stdio (recommended, no token needed)
claude mcp add --scope user narada -- bun run ~/.config/narada/server.ts

# loopback HTTP (requires running bridge)
claude mcp add --scope user --transport http narada http://127.0.0.1:4040/mcp \
  --header "Authorization: Bearer $(cat ~/.narada/token)"
```

## Privacy & Local Surfaces

- **No cloud required:** SQLite (`~/.narada/narada.db`, WAL, mode `0600`) is the source of truth.
- **RAM-only Live View:** live prompt/thinking text stays in memory (last 500 events/session, 30 min TTL) and is never persisted to SQLite, logs, or backups.
- **Loopback-only ports:** `127.0.0.1:4040` (bridge HTTP + SSE, bearer token protected) and `127.0.0.1:4318` (OTLP/HTTP JSON receiver, numbers/metadata only).
- **Optional Chrome extension:** [`extensions/live-relay/`](extensions/live-relay/README.md) can relay `web:claude` / `web:chatgpt` status strictly to `127.0.0.1:4040/api/live` (manual unpacked install only).
- **Design system:** See [`DESIGN.md`](DESIGN.md) for Dark (Obsidian & Ice Blue) and Light (Crisp Cobalt) tokens and layout rules.

## Backup & Restore

```bash
narada backup                         # ~/narada-backup-<time>.tar.gz (tokens excluded)
narada restore <file> --yes           # safely restores store + config snapshot
```
