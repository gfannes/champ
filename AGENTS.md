# Agent instructions: using AMP

## Purpose and scope

This repository contains the Ampersand Metadata Protocol (AMP) and champ, its CLI/LSP implementation. Use AMP to keep work discoverable and its state durable across agent sessions.

This is a bootstrap guide, not the complete protocol specification. It does not grant permission to execute a recorded plan. Follow the user's requested scope and applicable approval requirements.

## Start here

- Read the work item's context, open questions, WBS, and acceptance criteria before acting.
- Read [AMP syntax](doc/syntax.md) before changing definitions, aliases, workers, or relationships.
- Read [champ queries](doc/query.md) and the [README](README.md) before discovering or validating work with champ.
- Read [LSP documentation](doc/lsp.md) when working on editor integration.
- Read the [AI integration context](wbs/epic/ai/&.md) and [onboarding roadmap](wbs/epic/ai/onboard.md). Recorded tasks are not evidence of completed capabilities; check their status and validation.

Documentation currently mixes reference material, proposals, and older notes. In particular, `doc/priority.md` is a proposal, not the implemented ranking algorithm. Do not treat historical material in `wbs/` as a current AMP specification. When behavior is unclear, check the relevant implementation and tests, and report discrepancies rather than inventing rules:

- `src/amp/parse.zig`, `Meta.zig`, `Node.zig`, and `Wbs.zig`: metadata parsing, types, and aggregation.
- `src/mero/forest.zig`: source structure, file/folder scope, and reference resolution.
- `src/qry.zig`, `src/app/plan.zig`, and `src/cfg/`: query behavior and configuration.

The planned `doc/amp/` and `doc/champ/` split has not been performed. Update these reading routes when documents move; avoid duplicating a full specification here.

## AMP essentials

- `&&name` defines a relative name; `&&:project:name` defines an absolute path. `&name` references a definition. Preserve existing identifiers and references; a rename can affect other files.
- Prefer definitions supplied by configured folder/file-name autodef. Check the applicable autodef settings and existing structure before adding an explicit definition; do not redundantly define an entity already named by its folder or file. Add explicit definitions only where needed, such as named sections within a file. Do not remove existing identifiers without checking references.
- Make explicit definition tokens part of the wording instead of repeating their name: write `Define documentation &&boundaries`, not `Define documentation boundaries &&boundaries`. Apply the same convention to headings and bullets while keeping the text understandable.
- Relationships are meaningful: an ordinary reference makes its target an ancestor of the referencing node; a trailing `&` reverses the direction. Do not use relationship annotations merely to express execution sequence.
- Use square-bracket status markers only on bullets: `- [ ]` Todo, `- [*]` Go, `- [/]` WIP, `- [?]` Question, `- [!]` Blocked, and `- [x]` Done. Hashtag-based headings use status keywords instead, such as `# TODO`, `## WIP`, and `## DONE`. Do not mark work done without checking its acceptance criteria.
- Use WBS annotations such as `&=epic` and `&=story` for structured work items. Omit `&=task` on one-line task bullets; their status marker is sufficient for the authoring convention. Do not assume these bullets match WBS-filtered queries without checking champ's semantics.
- `&#10` supplies order; `&@name` assigns a worker; `&$1d5h` supplies estimated cost. Do not invent owners, estimates, dates, or priority values.
- Metadata has field-specific scope and aggregation. Do not assume every field simply inherits from its parent. File-opening paragraphs and folder `&.md` files can have wider scope than ordinary text.
- Follow local structure and naming conventions. Use concise outcomes, actionable tasks, and observable acceptance criteria.
- Mark unresolved decision points and open questions with `[?]` bullets instead of hiding them in `[ ]` execution tasks. Phrase the decision concisely; put options, trade-offs, constraints, and any recommendation in unmarked child bullets. Distinguish decisions needing agreement from factual checks that can be investigated. Do not silently choose an option or treat dependent execution as ready before the decision is resolved. When a question is resolved, replace its `[?]` bullet with actionable `[ ]` TODO bullets reflecting the agreed decision; refine existing tasks rather than duplicating them. Retain useful decision context and rationale in unmarked child bullets. Do not merely mark the question done or imply that the resulting work is complete. Review each WBS for missing decision points; absence of `[?]` is not evidence that everything is clear.
- Keep each status-marked task bullet concise and identifiable when returned by `champ pl`, so a human can scan many tasks. Put supporting context, scope, examples, and constraints in indented child bullets without status markers. Use a status marker on a child only when it represents a separate actionable task. Supporting child bullets do not make a concise task require `&=task`.

Example work breakdown (illustrative, not an assignment):

```text
# TODO Enable a &&capability &=epic
## TODO Deliver a useful &&increment &=story
- [ ] Implement the agreed behavior.
  - Follow the approved scope and validate against the acceptance criteria.
```

## Using champ

- Discover CLI options with `zig build run -- --help`, or `champ --help` when an appropriate built executable is available.
- `champ pl '='` finds WBS-labelled work subject to plan filters; it is not a complete inventory.
- Plan defaults to Todo, Go, WIP, Question, and Blocked. Queries also apply worker and date filters: normally unassigned work plus the configured default worker, and an effective date cutoff of today. An absent result does not prove that an item does not exist.
- Quote shell metacharacters in query arguments. Check query semantics before broadening filters.
- CLI query output is lowest-to-highest priority by default; `--reverse` displays highest first.
- Use `champ ch` for annotation diagnostics. Check the selected groves and source locations before attributing diagnostics to the current change; configuration may include unrelated workspaces.
- Do not change global grove configuration or edit other workspaces without authorization.

## Validation and handoff

- Review the diff and relevant annotation diagnostics for AMP/documentation edits. Report unavailable checks and pre-existing issues; do not claim validation that was not performed.
- For implementation changes, use relevant tests. The repository documents `zig build` and `zig build test`; documentation-only edits do not automatically require a full build.
- Keep durable work state with the work item: current status, material decisions, changed files, validation results, blockers, and the next action with its approval state. Keep it concise rather than copying the chat transcript.
- Before stopping, update only statuses justified by completed work. On resumption, re-read the files and confirm the current state instead of relying on prior chat history.

## Other workspaces and agent tools

This file lives at the champ repository root. It does not automatically govern other AMP workspaces or grant access to them. Other workspaces need their own entry instructions linking shared AMP references and local conventions.

Do not assume every agent loads `AGENTS.md` automatically or with identical scope. If it has not been loaded, explicitly ask the agent to read it. Verifying current Rovo Dev and Codex instruction-loading behavior remains part of the onboarding roadmap.
