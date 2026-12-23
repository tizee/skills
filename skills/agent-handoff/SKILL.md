---
name: agent-handoff
description: "Write a self-contained handoff for a subagent, another agent, or a new session. Use before you delegate implementation work, or when the user asks for a handoff, a delegation prompt, or a brief for another agent."
---

# Agent Handoff

Make all decisions before the handoff. Write it for a stranger who cannot see this conversation.

Include:

- **Context**: the goal, the reason for it, and the relevant files as `file_path:line_number`.
- **Decisions already made**: each with its reason, so the receiver does not reopen it.
- **Steps in phases**: each phase ends with a verification command.
- **Done criteria**: conditions that a machine can check.
- **Scope boundaries**: what the receiver must not change.
- **Known traps**: each with the correct fix.

If a decision is still open, settle it first. Ask the user when only the user can decide.
