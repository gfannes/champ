# TODO Support AI agent onboarding for AMP and champ &=epic

Outcome: a fresh Rovo Dev or Codex session can find the relevant references, interpret and edit AMP correctly, use champ, and resume a small piece of work without prior chat history.

- Keep language concise and concrete.
- Use square-bracket status markers only on bullets, such as `- [ ]` and `- [/]`. Use status keywords on hashtag-based headings, such as `# TODO`, `## WIP`, and `## DONE`.
- Keep task bullets short enough to scan in `champ pl`; put supporting details in unmarked child bullets.
- Keep reference documentation authoritative; agent instructions link to it rather than duplicate it.
- This WBS records planned work; execution requires approval.
- Sequence: agree boundaries, reorganize docs, complete reference coverage, add onboarding instructions, then run the pilot.
- Deferred: lifecycle automation, cross-machine sync/access infrastructure, and champ feature changes. Record pilot findings before proposing these separately.

## TODO Define documentation &&boundaries &=story

Outcome: each topic has one authoritative home, with current behavior separated from proposals and workflow preferences.

- [?] Where should each documentation topic live?
  - The AMP/champ split is agreed; confirm the topic map before moving documents.
  - Separate AMP syntax/semantics, champ behavior, and personal workflow conventions.
- [?] Where do autodef and scope rules belong?
  - Distinguish semantic rules from champ filesystem conventions such as `&.md`.
  - Cover file and folder scope.
  - Proposal: document generated-name behavior under champ and the resulting definition semantics under AMP.
- [ ] Classify existing documents.
  - Identify current reference, workflow conventions, proposals, and obsolete material.
  - Propose destinations to inform the topic-map decisions; wait for agreement before moving documents.
- [?] Where should proposals and workflow notes live?
  - Consider labelled sections in `doc/` versus planning material in `wbs/`.
  - Keep proposals distinct from current reference; avoid reorganizing unrelated `wbs/` content.

Acceptance: the agreed topic map covers the existing docs and missing topics, and identifies proposals without treating them as implemented features.

## TODO Correct and &&reorganize existing documentation &=story

Outcome: readers can distinguish AMP from champ and trust the retained reference material.

- [ ] Split AMP and champ documentation.
  - Use `doc/amp/` and `doc/champ/` according to the agreed topic map.
  - Split mixed documents where necessary.
- [ ] Replace outdated architecture and syntax descriptions.
  - Use verified current equivalents; remove obsolete claims with no current equivalent.
- [ ] Correct known reference inaccuracies.
  - Check source and tests before correcting claims.
  - Cover plan status defaults, ranking versus displayed order, date filtering, `fui.zon`, and implemented WBS levels.
- [ ] Separate proposals and workflow notes from reference.
  - Include the proposed priority model.
  - Use the agreed destinations; do not reorganize unrelated `wbs/` content.
- [ ] Update documentation entry points and links.
  - Update the root README and affected links so both references remain discoverable.

Acceptance: retained claims describe current behavior, proposals are explicitly identified, and moved documentation remains reachable through valid links.

## TODO Complete the AMP and champ &&reference documentation &=story

Outcome: a reader can author annotations and use champ without inferring essential rules from source code.

- [ ] Document AMP annotation syntax.
  - Cover definitions, aliases, references, relationship direction, workers, statuses, WBS, order, dates, and cost.
  - Include minimal valid examples.
- [ ] Document annotation placement and scope.
  - Cover Markdown, source comments, opening paragraphs, and folders according to the agreed boundaries.
- [ ] Document metadata inheritance and aggregation.
  - Cover status, workers, effective order and offsets, exclusive order, earliest date, and WBS.
  - Distinguish own cost from descendant cost.
- [ ] Document champ configuration and defaults.
  - Cover grove configuration and selection, extension/size/count limits, autodef, and `default_worker`.
- [ ] Document CLI and query behavior.
  - Cover commands, help discovery, validation, selectors, implicit filters, and WBS thresholds.
  - Include aliases, ranking, display direction, and report formats.
- [ ] Add practical setup and usage examples.
  - Include Helix/LSP setup and end-to-end annotation/discovery.
  - Verify examples against the implementation.

Acceptance: examples and documented defaults have been checked, essential semantics have one authoritative description, and any unresolved implementation behavior is explicitly identified.

## TODO Provide thin agent onboarding &&instructions &=story

Outcome: agents receive a small entry point with task-specific reading routes instead of a second AMP specification.

- [ ] Verify agent instruction discovery and scope.
  - Check current Rovo Dev and Codex documentation.
  - Record supported automatic loading, scope, and access constraints.
- [?] Which explicit agent startup route should we use?
  - Decide after checking instruction-loading behavior.
  - Consider an explicit read request versus a reusable startup prompt when automatic loading is unavailable.
- [/] Create repository `AGENTS.md`.
  - Provide orientation and reading routes for editing AMP, using champ, and changing champ itself.
  - [x] Create bootstrap `AGENTS.md`
  - [ ] Review and finalize `AGENTS.md`.
    - Incorporate the documentation rework and pilot feedback before closing the epic.
- [ ] Add agent working rules.
  - Preserve identifiers and references; follow local conventions.
  - Distinguish proposals from current behavior and seek approval before executing planned work.
- [ ] Link verified validation commands.
  - Cover builds, targeted tests, and annotation checks.
  - Explain which checks apply to documentation-only changes.
- [?] How should other workspaces link AMP guidance?
  - Decide how shared references are located across machines and how local instructions link to them.
  - Distinguish shared references from local instructions; do not modify those workspaces in this epic.
- [?] Where should minimal handoff state be stored?
  - Consider a section with the work item versus a separate linked handoff document.
  - Proposed content: current work item, decisions, changed files, validation results, blockers, and the next approved action.
  - Keep this a minimal documentation convention, not a workflow automation project.

Acceptance: instructions stay concise, link to authoritative references, and explain startup and handoff without depending on this conversation or undocumented machine-specific assumptions.

## TODO Validate onboarding and handoff with a &&pilot &=story

Outcome: both agents can use the documentation and durable work state to make a bounded, reviewable contribution.

- [?] Which small task should be the onboarding pilot?
  - Agree scope, acceptance criteria, and permitted edits before starting.
  - Start execution only after selecting the task and resolving applicable onboarding decisions.
- [ ] Test fresh-agent WBS understanding.
  - Start fresh Rovo Dev and Codex sessions using only the defined entry instructions.
  - Verify each can find this WBS and explain its status, next task, and relevant AMP rules.
- [ ] Test work discovery through champ.
  - Verify each session can discover the selected work and explain relevant implicit filters.
  - Record environment/access limitations explicitly.
- [ ] Complete and validate the approved pilot task.
  - Run applicable checks; update its AMP status and minimal handoff information.
- [ ] Test fresh-session handoff.
  - Use a session without prior chat history.
  - Verify it identifies completed and remaining work, validation evidence, and the next action requiring approval.
- [ ] Record findings and close onboarding gaps.
  - Separate documentation fixes from deferred champ or workflow feature requests.

Acceptance: both agents pass the reading/discovery exercise, the approved contribution is validated, and a fresh session can resume from durable information without guessing. Record any untested agent or environment rather than claiming success.
