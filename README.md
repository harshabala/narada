# Narada

**One local-first macOS context hub for all your coding agents — Claude Code, Grok, and Antigravity.**  
Every session starts from a short, byte-stable project brief instead of re-reading the repo from scratch. Everything stays on your Mac (`~/.narada/narada.db`, `127.0.0.1:4040` bridge, optional `127.0.0.1:4318` OTLP receiver).

![Narada macOS Hub — Light mode with inline titlebar, pinned 9-tab workspace, and Live HUD](docs/screenshots/hero-light.png)

## Problems Narada Solves

Working across multiple coding agents usually breaks down in five predictable ways:

| Problem | How Narada Fixes It |
|---|---|
| **Cold starts waste tokens** | Every new session reads a byte-stable 2,000-token project brief (`prefixId` / `briefId`) instead of re-scanning the entire repo. |
| **Lost context between tools** | Handoffs, decisions, dead ends, and commit provenance live in one local SQLite store shared across Claude Code, Grok, and Antigravity. |
| **Agents overwrite each other** | Atomic task claims and timed leases lock work until finished, released (**Unlock**), or extended (**Extend +15m**). |
| **No visibility into what's running** | **Live HUD**, **Digest**, and **Resonance Map** show active plans, touched files, stale `>48h` handoffs, and waiting approvals in one glance. |
| **Hidden token & cache waste** | **Usage & OTel** tracks tokens before first edit, 7-day cache-hit ratio, waste flags, and local `127.0.0.1:4318` telemetry (numbers only, zero prompt text saved). |

## Screenshots (Dark & Light)

### Live HUD
Real-time agent state, active plan, and Fog-of-War file map (RAM-only — prompt text is never stored to disk).

| Dark Mode (Obsidian & Ice Blue) | Light Mode (Crisp Cobalt) |
|---|---|
| ![Live HUD Dark](docs/screenshots/live-dark.jpg) | ![Live HUD Light](docs/screenshots/live-light.jpg) |

### Digest
Calm 24h/7d cross-project summary, waiting approvals, stale handoffs, and embedded constellation map.

| Dark Mode | Light Mode |
|---|---|
| ![Digest Dark](docs/screenshots/digest-dark.jpg) | ![Digest Light](docs/screenshots/digest-light.jpg) |

### Settings & Observability Doctor
Local sync health (`127.0.0.1:4040`), bearer token controls, append-only audit log, and 8-check Observability Doctor.

| Dark Mode | Light Mode |
|---|---|
| ![Settings and Doctor Dark](docs/screenshots/settings-doctor-dark.jpg) | ![Settings and Doctor Light](docs/screenshots/settings-doctor-light.jpg) |

### Menu Bar Popover (420×600)
Glanceable active work, waiting gates, and quick dispatch from your macOS menu bar.

| Dark Mode | Light Mode |
|---|---|
| <img src="docs/screenshots/popover-dark.jpg" alt="Popover Dark" width="360" /> | <img src="docs/screenshots/popover-light.jpg" alt="Popover Light" width="360" /> |

### More Views

| Resonance Map | Memory | Usage & OTel |
|---|---|---|
| ![Resonance Map](docs/screenshots/resonance-map-dark.jpg) | ![Memory](docs/screenshots/memory-dark.jpg) | ![Usage & OTel](docs/screenshots/usage-dark.jpg) |
| AI tool ↔ project relays & approval gates | 2,000-token brief & SHA-256 learnings | First-edit cost, cache ratio & OTLP calls |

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
3. **Coordinate safely** — atomic task claims/leases prevent conflicting edits, and approvals pause risky actions until you click **Approve**.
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
