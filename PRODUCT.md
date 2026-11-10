# Product

<!-- impeccable:product-schema 1 -->

## Platform

macos

## Users
Autonomous agent developers, software engineers, and AI practitioners managing multi-agent workflows (Claude Code, Codex, Grok, Antigravity).

## Product Purpose
Narada runs CLI coding agents in the background and pings you only when they need approval or break tests. Success means multiple autonomous coding agents can run concurrently in the background without collisions, with clear handoffs, state tracking, and local supervisor governance.

## Positioning
Narada runs CLI coding agents in the background and pings you only when they need approval or break tests. 100% local SQLite ownership, loopback-only daemon, zero telemetry, native macOS speed and ergonomics, interoperable with any agent via MCP and CLI.

## Operating Context
Runs locally alongside the user's IDE, terminal, and git workspaces. Operates via a native macOS menu bar extra and multi-tab Hub window, local TypeScript daemon/bridge (127.0.0.1:4040), and stdio/HTTP MCP endpoints. Manages claims, leases, attention notifications, human-in-the-loop approvals, and daemon heartbeats.

## Capabilities and Constraints
- Loopback only: binds strictly to 127.0.0.1:4040 with bearer token authentication (`~/.narada/token`) and strict Host/Origin checking.
- Local SQLite database (`~/.narada/narada.db`) in WAL mode (file mode 0600) as the append-only event store and task lease engine.
- Optional markdown projections exported to local folder / markdown vault (`00-PRD.md`, `01-Dashboard.md`, `02-Handoff.md`, `04-Issues.md`, and optional `03-Timeline.md`).
- Multi-agent coordination: atomic claims, leases (heartbeats), handoff generation, event logging, and issue tracking.
- Vendor CLI execution engine (Codex, Grok ACP, Claude Code, Antigravity).
- No external authentication or user credentials transmitted off-box; zero-telemetry guarantee.

## Brand Commitments
- Name: Narada (the cosmic messenger/facilitator).
- Veena mark: Two-stroke swap evoking a veena string with a 2pt bindu at the crossing (13pt template in the menu bar).
- Kolam rules: Three 2pt dots and a hairline (kolam reduced to geometry in header chrome).
- NaradaTheme: Warm ink on parchment (`#F7F1EA` light surface, `#1C1814` dark surface / light ink, `#F4EDE4` dark ink).
- Accent: Cinnabar (`#C24A3A` primary, `#A63D31` pressed).
- Semantic status palette: `#3F7A64` (Live/Done), `#C23B3B` (Blocked), `#6B6FA8` (Needs review), `#C08A4A` (Stale/Planning/Bridge off), `#7C5CDB` (Linked export).
- Quiet and restrained native macOS typography: SF Pro only (Titles 15/semibold, Tracking -0.2, Body 12/regular, Chrome/meta 11/medium, Buttons 12/medium).

## Voice & Tone Guidelines
- Direct and utilitarian: Explain what Narada does in plain English without marketing fluff or buzzwords ("zero-cloud control plane", "coordination bus", "vault shard").
- Developer-first clarity: Standardize on the core value proposition: "Narada runs CLI coding agents in the background and pings you only when they need approval or break tests."
- Architectural precision: Describe technical mechanics accurately (100% local SQLite WAL, loopback 127.0.0.1:4040, MCP endpoint) rather than hand-wavy claims.

## Evidence on Hand
- Full local codebase with native Swift/SwiftUI menubar app (`menubar/Sources/Narada/`).
- TypeScript CLI and HTTP/SSE bridge (`cli.ts`, `http-server.ts`, `lib/`).
- Working test suite (`test_suite.ts`, `lib/vault.test.ts`, `lib/executors/executors.test.ts`).
- Real-agent verification fixtures (`fixtures/codex-live-turn-completed.jsonl`, `docs/executors.md`).
- Production event store and markdown projection samples.
- Note on absences: No remote cloud servers, no web dashboard, no telemetry services.

## Product Principles
- **Local-first absolute privacy**: 100% loopback, local SQLite storage, zero external telemetry or off-box data leakage.
- **Zero-touch autonomy with human-in-the-loop safety**: Agents execute tasks autonomously with atomic leases, but destructive or external actions require explicit human approval.
- **Native macOS craft and responsive feedback**: Instant glances, subtle haptics, low-overhead native Swift/SwiftUI popovers and multi-tab Hub with live status.
- **Open background supervisor with zero vendor lock-in**: Uniform MCP tools and CLI interfaces supporting Claude Code, OpenAI Codex, xAI Grok, Antigravity, and any standard MCP client.

## Accessibility & Inclusion
- Native macOS accessibility support (VoiceOver, high contrast modes, dynamic type where applicable).
- WCAG AA compliant semantic color contrast on both light parchment and dark surfaces.
- Full keyboard navigability (Escape to step back/close, Cmd+1..3 tab navigation in Hub window).
