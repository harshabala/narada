# Agent Operating Guidelines (PM-Driven Workflow)

This project is tracked by the Product Manager in Obsidian.

## Required Workflow for All Agents (Claude Code, Antigravity, OpenCode, Cursor, etc.):

1. **Before Coding (Get Context)**:
   - Run: `obsidian-pm context "<ProjectName>"` or use MCP tool `get_project_context(projectName: "<ProjectName>")`.
   - Read the PRD (`00-PRD.md`) and the active handoff note (`02-Handoff.md`).

2. **During / Finishing Work (Report Outcomes)**:
   - Never exit without updating the PM in plain English.
   - Use MCP tool `log_progress(...)` or CLI:
     ```bash
     obsidian-pm progress "<ProjectName>" --status in_progress --summary "Implemented user login and verified with tests"
     ```
   - Avoid dumping code diffs or compiler stack traces. Focus on what features were delivered, design decisions made, and blockers.

3. **Handing Off to Another Agent**:
   - When passing work to another agent or completing a phase:
     - Use MCP tool `create_handoff(...)` to specify `workCompleted` and `nextSteps`.
     - The next agent will pick up directly from this note.
