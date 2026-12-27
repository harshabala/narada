# Narada — Surfaces Needing Design Clarification in Stitch

**Date:** 2026-12-26  
**Stitch Project:** `Narada` (`projects/11116018149233574236`)  
**Status:** All core redesign screens are implemented, verified (`check_design.py` OK, `132/132` tests passing), and running in `/Applications/Narada.app`. The items below are **design ambiguities or places where Stitch shows data the local Narada backend does not emit yet**.

---

## 1. Execution Trace Waterfall & Inspector (`AgentPipeline.html`)
- **Stitch shows:** Nested parent-child trace spans (`run_4f91a`), token counts, dollar cost (`$0.04`), and full tool-call JSON input/output arguments.
- **Real backend emits:** Flat `audit` metadata (`id`, `ts`, `transport`, `tool`, `project`, `actor`, `ok`, `error_code`, `duration_ms`, `bytes_in`, `bytes_out`) and `events` (`id`, `ts`, `project`, `actor`, `type`, `summary`, `payload`). There are **no** `trace_id`, `span_id`, `parent_span_id`, redacted tool args, token counts, or dollar cost fields.
- **Question for Stitch:**
  - **Option A:** Redesign the waterfall to showcase flat `audit` + `event` rows cleanly (exact fields available today, no fabricated cost/tokens).
  - **Option B:** Confirm we should extend the local bridge schema with optional trace columns (`trace_id`, `span_id`, `parent_span_id`, `tokens_in`/`out`, redacted arg previews).

## 2. Task `Unlock` / `Release` & `+15 min` Lease Extend (`NaradaWorkspace.html`, `ProjectCapacity.html`)
- **Stitch shows:** Interactive `Unlock` / `Release` and `+15 min` extend-lease buttons.
- **Real backend emits:** Neither `BridgeClient.swift` nor `lib/http-server.ts` has an unclaim/release or extend-lease HTTP route. Today `Unlock` renders disabled with a tooltip and `+15 min` is omitted.
- **Question for Stitch:** Keep disabled state with explanation, hide both controls until endpoints ship, or design the confirmation/error states for new `/api/tasks/unclaim` and `/api/tasks/extend` endpoints.

## 3. Capacity Burn Chart & Live TPM (`ProjectCapacity.html`)
- **Stitch shows:** A 12-hour token burn chart and live TPM throughput readouts.
- **Real backend emits:** `CapacityPayload` only provides current `usedPct` (`0–100%`) per window and freshness status — no hourly buckets or live TPM numbers.
- **Question for Stitch:** Approve the current real-data design (`usedPct` bars per window with dashed empty markers for stale/unknown windows), or design a historical snapshot chart if we add polling history storage.

## 4. Project Settings GitHub PR / CI / Webhooks (`ProjectSettings.html`)
- **Stitch shows:** PR `#42`, CI check status, webhook status, per-commit diff stats (`+add/-del`), and force-push / auto-PR policy toggles.
- **Real backend emits:** `GitRepoService` reads local `git` only (`remote`, `branch`, `ahead/behind`, `dirtyCount`, commits). No GitHub API integration or push-policy backend exists.
- **Question for Stitch:** Lock the local-only Git status & sync history card as final, or scope a `gh` CLI integration design.

## 5. Overview PRD Attachments & Version History (`ProjectOverviewMinimal.html`)
- **Stitch shows:** `Attach file`, release history (`v0.9.4-beta`, `v0.9.3`, `v0.9.2`), and per-agent focus-area task splits.
- **Real backend emits:** `ProjectMetaStore` stores `prdMarkdown` text only (now rendered as formatted Markdown with headings, bullets, numbered lists, bold/italic/code, and dividers). `OwnerViewDTO` contains `sessions`, `withEdit`, `fresh`, `total`, `exact` only.
- **Question for Stitch:** Confirm formatted Markdown-only PRD + `OwnerViewDTO` metrics, or specify storage/UX for attachments and release snapshots.

## 6. Global Logs Columns & Skill Usage Counts (`GlobalLogs.html`, `SkillsLibrary.html`)
- **`GlobalLogs.html`:** Shows separate `Area / Skill` and `GitHub sync` columns (`StoreEvent` only has `id`, `ts`, `project`, `actor`, `type`, `summary`, `payload`).
- **`SkillsLibrary.html`:** Delete confirmation banner shows `"used 14 times across 3 projects"` (`SkillLibraryStore` scans local `SKILL.md` files only with no invocation tracking).
- **Question for Stitch:** Approve the simplified real-data columns (`Event · Project · AI tool · Type · Time`) and plain macOS Trash delete confirmation.

## 7. Internal Stitch Inconsistencies to Reconcile
- **`AppSettings.html` vs `DESIGN.md`:** `AppSettings.html` still displays **5 tabs** (separate `Storage & Vault`), whereas `DESIGN.md` specifies **4 tabs** (`General · AI Tools · Bridge & Security · About`) with Storage & Vault folded into `General`. Also shows "30-day audit log rotation" (not implemented).
- **`ProfilePopover.html`:** Shows a `"Work"` multi-workspace switcher, whereas Narada supports one local vault (`NaradaPaths.vault`). Currently replaced with `"Setup wizard"`.
- **Tab Order vs Keyboard Shortcuts:** Visible project tabs are `Activity · Attention · Pipeline · Overview · Capacity · Settings`, while shortcuts are currently `⌘1 · ⌘2 · ⌘5 · ⌘3 · ⌘4 · ⌘6`. Confirm whether to align `⌘3` → Pipeline, `⌘4` → Overview, `⌘5` → Capacity.
- **`WelcomeWizard.html` Step 3:** Only depicts the *post-connection* card (`Narada · Connected`), not the *first-time* **Adopt existing repo / Create new project** dual-card layout needed when starting fresh.
- **`MenuBarPopover.html`:** Hides action buttons on `Blocked` cards and shows `"Open notes"` unconditionally (currently real `Details` / `Copy context` / `•••` stay visible on `Blocked`, and `"Open notes"` is gated on Obsidian being configured).
- **Global Switch Style:** App Settings, Project Settings, System, and Sheets now use Stitch's `32×18` pill switch (`NaradaSwitchToggleStyle`) everywhere. Confirm whether `AppSettings.html` should match any remaining toggle placements.
