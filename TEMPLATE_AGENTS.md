# Agent operating guidelines

Narada is a local agent bus for coding agents. This repo is tracked in Narada as project "<ProjectName>".

## Required workflow

1. **Before coding**
   - Run `narada context "<ProjectName>"` or MCP `get_project_context`.
   - Read project context in `00-PRD.md` and the active handoff in `02-Handoff.md`.

2. **During / finishing work**
   - Update the PM in plain English before you exit.
   - MCP `log_progress(...)` or:
     ```bash
     narada progress "<ProjectName>" --status in_progress --agent "Grok" --summary "Implemented user login and verified with tests"
     ```

3. **Handing off**
   - MCP `create_handoff(...)` with `workCompleted` and `nextSteps`, or `narada handoff`.
