---
name: flutter-tdd-orchestration
description: Use when delivering a non-trivial QCopy Flutter feature from requirement discovery through PRD, UI design, architecture, TDD implementation, review, and merge, or when resuming that staged workflow.
---

# Flutter TDD Orchestration

Coordinate the repository's existing Claude role specifications as one Codex-compatible, stage-gated delivery workflow. Keep `.claude/agents/` as the source of truth; load only the role specification needed for the current stage.

## Required skills

Load applicable project skills before acting:

- `brainstorming` for requirement and design exploration.
- `doc-ops` for every SiYuan read or write.
- `flutter-ui` for UI design work.
- `flutter-dev` and `test-driven-development` for implementation.
- `to-issues`, `gitea-issue`, `using-git-worktrees`, `gitea-pr`, `receiving-code-review`, and `gitea-merge-pr` for their named delivery stages.
- `systematic-debugging` when tests or behavior fail unexpectedly.
- `verification-before-completion` before reporting success.

If a required skill or integration is unavailable, stop before the affected stage and report the missing dependency. Do not silently replace SiYuan or Gitea operations with invented results.

## Load role instructions

Read the complete matching file before doing that role's work:

| Stage | Source instruction |
|---|---|
| Product requirements | `.claude/agents/flutter-subagent-pm/AGENT.md` |
| UI/UX design | `.claude/agents/flutter-subagent-ui-designer/AGENT.md` |
| Architecture and task graph | `.claude/agents/flutter-subagent-architect/AGENT.md` |
| Engineering | `.claude/agents/flutter-subagent-engineer/AGENT.md` |
| Issue slicing | `.claude/agents/to-issues/AGENT.md` |
| Full lifecycle and gates | `.claude/agents/flutter-tdd-orchestrator/AGENT.md` |
| Architect-to-engineer contract | `.claude/agents/flutter-tdd-orchestrator/protocols/a2a_handoff.md` |

Treat Claude-specific tool names as intent, not literal Codex APIs:

| Claude instruction | Codex adaptation |
|---|---|
| `Agent(subagent_type=...)` | Perform the role locally unless the user or project instructions explicitly authorize subagents. If authorized, delegate only bounded independent work. |
| `AskUserQuestion` | Ask the user directly. In Plan mode, the structured input tool may be used when available. |
| `Skill("name")` | Load and follow the matching available Codex skill. |
| `Bash` | Use the shell tool with the repository working directory. |
| `Read`, `Grep`, `Glob` | Use filesystem reads and `rg`/`rg --files`. |
| `mcp__siyuan-sisyphus__fs` | Follow `doc-ops`; never fabricate a successful document operation. |

Codex system and user instructions override conflicting source-agent assumptions. In particular, do not spawn agents merely because a Claude role file calls for one.

## Stage gates

Use the full orchestrator file for exact contracts. Preserve these gates:

1. Establish the module, scope, exclusions, abnormal flows, acceptance criteria, and non-functional requirements.
2. Produce and read back the requirement consensus in SiYuan.
3. Produce the PRD, review every assumption with the user, and obtain explicit approval.
4. Produce the UI design, review every assumption with the user, and obtain explicit approval.
5. Produce the architecture and valid A2A payload, review every assumption and task boundary, and obtain explicit approval.
6. Create the release branch only after architecture approval.
7. Confirm tracer-bullet slices and dependencies before creating issues.
8. Create each feature worktree from `master`; target PRs at the release branch, never `master`.
9. Implement one task per worktree with RED-GREEN-REFACTOR and the engineer contract.
10. Review, score, fix, and merge each PR; then run full verification and sync the acceptance checklist.

Never advance past a review or confirmation gate on an assumption. Never claim a document, issue, branch, PR, merge, or test result exists without tool evidence.

## Role execution

When subagents are not explicitly authorized, emulate role isolation locally:

1. Read only the inputs declared by the role contract.
2. Keep changes within the declared module or worktree.
3. Return the role's output contract, including assumptions, unresolved questions, status, and evidence.
4. Pause for the orchestrator's user-review gate before adopting the output downstream.

For architecture handoff, validate `flutter_tdd_a2a/v2` against the protocol file before engineering begins. Reject incomplete API schemas, missing Clean Architecture layers, absent acceptance tests, or scope mismatches.

## Quick checks

Before each transition, verify:

- Required input paths and identifiers are real and were read successfully.
- SiYuan writes were read back.
- User assumptions were reviewed individually.
- The current branch/worktree matches the branch strategy.
- Tests demonstrate RED before implementation and GREEN afterward.
- PR base is the current release branch.
- Review score and merge commit come from actual tool output.

## Common mistakes

- Loading every role document at once: load progressively by stage.
- Copying Claude tool syntax literally: use the adaptation table.
- Treating a skill invocation as completed work: skills provide instructions; tools provide evidence.
- Skipping user confirmation because the role made a reasonable assumption: assumptions must still be confirmed.
- Creating horizontal layer issues: use thin, demonstrable tracer-bullet slices.
- Starting engineering with an invalid A2A payload: return it to architecture for correction.
