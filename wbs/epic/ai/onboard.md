# TODO Support AI agent onboarding for AMP and champ &=epic

Outcome: a fresh Rovo Dev or Codex session can find the relevant references, interpret and edit AMP correctly, use champ, and resume a small piece of work without prior chat history.

- Keep language concise and concrete.
- Use square-bracket status markers only on bullets, such as `- [ ]` and `- [/]`. Use status keywords on hashtag-based headings, such as `# TODO`, `## WIP`, and `## DONE`.
- Keep task bullets short enough to scan in `champ pl`; put supporting details in unmarked child bullets.
- Keep reference documentation authoritative; agent instructions link to it rather than duplicate it.
- This WBS records planned work; execution requires approval.
- Sequence: agree boundaries, reorganize docs, complete reference coverage, add onboarding instructions, then run the pilot.
  - Confirmed priority: complete the documentation before investigating pilot usability gaps or implementing champ changes.
- Pilot focus: make champ itself and its output usable by AI agents through a bounded, evidence-based increment; agree the concrete changes before implementation.
- Deferred: lifecycle automation, cross-machine sync/access infrastructure, and champ changes beyond the agreed pilot scope.

## TODO Define documentation &&boundaries &=story

Outcome: each topic has one authoritative home, with current behavior separated from proposals and workflow preferences.

- [x] Map documentation topics using the agreed boundaries.
  - Proposed AMP homes (paths are planned, not created):
    - `doc/amp/syntax.md`: annotation tokens and minimal examples for definitions, aliases, references, workers, statuses, WBS, order, dates, and cost.
    - `doc/amp/storage.md`: filesystem-to-node mapping, autodef, Markdown/source-comment placement, opening paragraphs, file/folder scope, and folder annotations such as `&.md`.
    - `doc/amp/relationships.md`: path/source parents, reference resolution, aliases as path prefixes, relationship direction, and direct/transitive ancestors.
    - `doc/amp/metadata.md`: field meanings, implemented WBS levels, inheritance and aggregation, effective/exclusive order, dates, workers, status, and own versus descendant cost.
  - Proposed champ homes (paths are planned, not created):
    - `doc/champ/config.md`: grove configuration and selection, configuration paths and precedence, extension/size/count limits, `default_worker`, and LSP settings. Link to AMP for stored folder annotations and autodef semantics.
    - `doc/champ/cli.md`: help discovery, commands and aliases, command-specific defaults, diagnostics, edit/output options, report formats, and practical terminal examples.
    - `doc/champ/query.md`: query composition, selectors and thresholds, implicit worker/date filters, ranking, and displayed result direction. CLI/LSP documentation describes command-specific behavior and links here for shared rules.
    - `doc/champ/lsp.md`: editor setup, supported requests, navigation, diagnostics presentation, reload behavior, and Helix examples; link to configuration and query rules.
  - Other documentation homes:
    - `README.md`: concise project orientation, build/test commands, and links to AMP, champ, and process documentation; do not retain a second partial specification.
    - `doc/process/init.md`: the existing daily initialization checklist; retain personal choices as usage conventions and correct stale command/configuration references during review.
    - `doc/process/agent.md`: explicit startup requests, shared-reference access, agent instruction loading, approved execution, nested handoff, and distilling completed work. Keep it a practical checklist, not a second AMP specification.
    - `AGENTS.md`: thin repository entry point and local rules, linking to authoritative reference and process documentation.
  - Scope is topic coverage, not a claim that the proposed paths exist or their future contents are already verified. Wider moves and new documentation still require approval.
  - AMP covers everything that impacts how information is stored and interpreted, including filesystem-to-node mapping, autodef, generated definitions, and file/folder scope such as `&.md`.
  - Champ covers CLI behavior, the query language, LSP, and champ grove configuration.
  - `doc/` contains correct documentation of available functionality or fixed specifications; TODOs and change/improvement annotations are allowed without treating proposed behavior as current fact.
  - `wbs/` contains work under development with a clear work breakdown approach; most AMP WBS metadata (`&=<wbs>`) is expected here, not exclusively.
  - `misc/` contains loose ideas, proposals, workflow notes, and exploratory or historical material outside current documentation or structured development work.
  - Only the loose-document moves below are approved; the wider documentation reorganization remains pending approval.
- [x] Classify remaining documents.
  - `doc/syntax.md`: partial AMP reference mixing syntax, storage, and relationships. Split across the AMP homes above after checking source/tests; metadata coverage needs expansion.
  - `doc/query.md`: champ query reference; move to `doc/champ/query.md`, link annotation-value semantics to AMP, and verify defaults and result-order claims.
  - `doc/sort.md`: older, incomplete champ ranking description overlapping query documentation. Merge any verified useful detail into `doc/champ/query.md`; remove the redundant document only after preserving referenced identifiers.
  - `doc/lsp.md`: champ editor reference; move to `doc/champ/lsp.md`, updating links and separating shared configuration/query rules from LSP-specific behavior.
  - `doc/process/init.md`: documented personal checklist, correctly located. Review its stale `fui.zig` reference against current configuration and distinguish personal order conventions from tool behavior.
  - `README.md`: mixed orientation, implemented feature descriptions, outdated future claims, and unfinished syntax/workflow fragments. Retain orientation and build/test entry points; move verified detail to the topic homes and remove obsolete fragments.
  - `misc/concept.md`, `misc/priority.md`, and `misc/wbs.md`: historical architecture, a proposed ranking model, and exploratory WBS guidance respectively. Keep outside reference; do not promote unverified claims or speculative WBS levels.
  - Reference-preservation constraints: `wbs/epic/Support multi-definitions.md` uses `&syntax`; `src/amp/Date.zig` and `src/amp/Node.zig` use `&node:sort:`. Preserve intended targets with suitable aliases when splitting/merging; review generated paths before removing redundant definitions.
  - Link updates needed in `README.md`, `AGENTS.md`, and the LSP query links. No files moved or reference claims corrected in this mapping pass; unrelated `wbs/` content remains out of scope.
  - Validation: inventoried all five remaining documents under `doc/`, reviewed README and the three retained `misc/` notes, and searched in-repository links and relevant AMP references. Map coverage, ASCII, and whitespace checks passed. Annotation diagnostics were not rerun for this mapping-only edit; source/test correctness review remains pending, and cross-workspace references were not checked.
- [x] Move identified loose documents to `misc/`.
  - Moved `priority.md` (proposal), `process.md` (personal routine), `concept.md` (historical architecture), and `wbs.md` (exploratory WBS guidance) from `doc/`; retained contents and explicit identifiers.
  - Follow-up decision: documented processes belong in `doc/process/` as small situation-specific checklists, distinct from AMP/champ reference. Moved `misc/process.md` to `doc/process/init.md`; subsequently removed the redundant opening definitions supplied by autodef. Loose workflow ideas remain in `misc/`.
  - Validation: the initial four moves preserved file contents exactly; no stale Markdown links were found. Later process relocation also preserved contents before the approved autodef cleanup; whitespace checks passed.
  - Annotation check after the initial moves: repository-only `champ ch` reported 13 issues, none located in `AGENTS.md` or this roadmap. The process notes retain an unresolved external `&pim:IvyLee` reference; annotation diagnostics were not rerun after the process relocation or autodef cleanup.
  - Folder-derived AMP paths changed with relocation; no in-repository references to the moved names were found. Cross-workspace references were not checked.
- [x] Record repository folder use in `AGENTS.md`.
  - The folder decision is resolved; remaining documentation review and reorganization are not complete.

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
- [ ] Review remaining reference for loose material.
  - The priority proposal and identified loose notes have moved to `misc/`.
  - Separate any remaining loose material using the agreed folder rules; do not reorganize unrelated `wbs/` content.
- [ ] Update documentation entry points and links.
  - Update the root README and affected links so both references remain discoverable.

Acceptance: retained claims describe current behavior, proposals are explicitly identified, and moved documentation remains reachable through valid links.

## TODO Complete the AMP and champ &&reference documentation &=story

Outcome: a reader can author annotations and use champ without inferring essential rules from source code.

- [ ] Document AMP annotation syntax.
  - Cover definitions, aliases, references, relationship direction, workers, statuses, WBS, order, dates, and cost.
  - Include minimal valid examples.
- [ ] Document AMP storage mapping and scope.
  - Cover filesystem-to-node mapping, autodef, Markdown, source comments, opening paragraphs, and file/folder scope.
- [ ] Document metadata inheritance and aggregation.
  - Cover status, workers, effective order and offsets, exclusive order, earliest date, and WBS.
  - Distinguish own cost from descendant cost.
- [ ] Document champ configuration and defaults.
  - Cover grove configuration and selection, extension/size/count limits, and `default_worker`.
  - Link to AMP for autodef and storage-mapping rules rather than duplicating them.
- [ ] Document CLI and query behavior.
  - Cover commands, help discovery, validation, selectors, implicit filters, and WBS thresholds.
  - Include aliases, ranking, display direction, and report formats.
- [ ] Add practical setup and usage examples.
  - Include Helix/LSP setup and end-to-end annotation/discovery.
  - Verify examples against the implementation.

Acceptance: examples and documented defaults have been checked, essential semantics have one authoritative description, and any unresolved implementation behavior is explicitly identified.

## TODO Provide thin agent onboarding &&instructions &=story

Outcome: agents receive a small entry point with task-specific reading routes instead of a second AMP specification.

- [ ] Document agent instruction loading and external access.
  - Use current Rovo Dev and Codex documentation to describe supported instruction loading and scope.
  - Explain how to grant read access to shared guidance outside the workspace, including session/launch constraints and what to do when access is blocked; do not require write access just to read references.
  - Identify any undocumented or untested behavior rather than assuming both agents work identically.
- [ ] Document the explicit agent startup request.
  - Agreed baseline: explicitly ask the agent to read the workspace `AGENTS.md` and selected work item, follow relevant reading routes, and summarize current state, unresolved decisions, and the next action requiring approval.
  - State whether the session is read-only or specify the approved task and permitted edits; reading a recorded plan does not authorize execution.
  - Do not depend on automatic instruction loading. Document loading and access separately; saved prompts and other startup optimizations can wait until the basic system works.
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
- [ ] Document shared AMP guidance across workspaces.
  - Agreed: use the common champ checkout location; repository layouts are the same across machines, so no per-machine discovery mechanism is needed.
  - Explicit startup requests identify shared guidance through `champ/AGENTS.md` and its relevant reading routes, alongside the current workspace's local instructions and selected work item.
  - Distinguish shared AMP references from champ-repository-specific rules; do not copy the specification or assume champ-local conventions apply elsewhere.
  - If shared guidance is inaccessible, report the limitation so read access can be configured; a link does not itself grant access.
  - Do not modify other workspaces in this epic.
- [ ] Document nested work-item handoff.
  - Agreed: keep information and status together in the nested work breakdown; no dedicated `Current state` section or separate handoff document.
  - Use status annotations to identify DONE/TODO/WIP work, blockers, and decision points so a fresh session can see where work stopped.
  - Keep decisions, changed files, validation evidence, limitations, and approval constraints as unmarked child bullets under the relevant work items; avoid duplicate summaries and session logs.
  - Once a substantial body of work is complete, rework it into a concise information nugget, potentially moving it to `doc/` when it meets the documentation conventions. Preserve useful outcomes and any unfinished work; reorganization still requires approval.
  - Keep this a documentation convention, not a workflow automation project.

Acceptance: instructions stay concise, link to authoritative references, and explain startup and handoff without depending on this conversation or undocumented machine-specific assumptions.

## TODO Validate onboarding and handoff with a &&pilot &=story

Outcome: both agents can use the documentation and durable work state to make a bounded, reviewable contribution.

- [ ] Identify champ usability gaps for the pilot.
  - Selected focus: the necessary rework of champ and its output to make champ itself usable by AI agents.
  - Exercise help discovery, work queries, output interpretation, and locating source information; record concrete obstacles against existing behavior before proposing changes.
  - Distinguish documentation or invocation gaps from changes needed in champ itself; do not assume a new output format is required.
- [?] Which bounded champ changes should the pilot deliver?
  - Use the observed usability gaps to agree the first increment, observable acceptance criteria, and permitted edits.
  - Keep unrelated champ redesign outside the pilot; implementation requires approval and applicable onboarding preparation.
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
