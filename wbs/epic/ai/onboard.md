# WIP Support AI agent onboarding for AMP and champ &=epic &#0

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
  - Approved AMP homes, created under the requested `syntax/` folder:
    - `doc/amp/syntax/&.md`: topic index, relying entirely on folder autodef.
    - `doc/amp/syntax/definition.md`: annotation tokens and examples, definitions, aliases, workers, and statuses.
    - `doc/amp/syntax/storage.md`: filesystem-to-node mapping, autodef, placement, opening paragraphs, and file/folder scope.
    - `doc/amp/syntax/relationship.md`: reference resolution, aliases, direction, and direct/transitive ancestors.
    - `doc/amp/syntax/metadata.md`: values, implemented WBS levels, field-specific aggregation, order caveats, dates, workers, status, and cost.
  - Approved champ homes, created:
    - `doc/champ/config.md`: grove configuration and selection, configuration paths and precedence, extension/size/count limits, `default_worker`, and LSP settings. Link to AMP for stored folder annotations and autodef semantics.
    - `doc/champ/cli.md`: help discovery, commands and aliases, command-specific defaults, diagnostics, edit/output options, report formats, and practical terminal examples.
    - `doc/champ/query.md`: query composition, selectors and thresholds, implicit worker/date filters, ranking, and displayed result direction. CLI/LSP documentation describes command-specific behavior and links here for shared rules.
    - `doc/champ/lsp.md`: editor setup, supported requests, navigation, diagnostics presentation, reload behavior, and Helix examples; link to configuration and query rules.
  - Other documentation homes:
    - `README.md`: concise project orientation, build/test commands, and links to AMP, champ, and process documentation; do not retain a second partial specification.
    - `doc/process/init.md`: the existing daily initialization checklist; retain personal choices as usage conventions and correct stale command/configuration references during review.
    - `doc/process/agent.md`: explicit startup requests, shared-reference access, agent instruction loading, approved execution, nested handoff, and distilling completed work. Keep it a practical checklist, not a second AMP specification.
    - `AGENTS.md`: thin repository entry point and local rules, linking to authoritative reference and process documentation.
  - The reference split and correctness review were approved and performed. The [agent checklist](../../../doc/process/agent.md) now covers onboarding. Pilot validation remains pending.
  - AMP covers everything that impacts how information is stored and interpreted, including filesystem-to-node mapping, autodef, generated definitions, and file/folder scope such as `&.md`.
  - Champ covers CLI behavior, the query language, LSP, and champ grove configuration.
  - `doc/` contains correct documentation of available functionality or fixed specifications; TODOs and change/improvement annotations are allowed without treating proposed behavior as current fact.
  - `wbs/` contains work under development with a clear work breakdown approach; most AMP WBS metadata (`&=<wbs>`) is expected here, not exclusively.
  - `misc/` contains loose ideas, proposals, workflow notes, and exploratory or historical material outside current documentation or structured development work.
  - Approval covers this topic map, the reference split under `doc/amp/syntax/` and `doc/champ/`, and correctness review; champ implementation changes remain outside this documentation pass.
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

- [x] Split AMP and champ documentation.
  - AMP topics now live under `doc/amp/syntax/`, as requested; configuration, CLI, query, and LSP pages live under `doc/champ/`.
  - Replaced the old syntax file with focused topics and merged sorting into the query reference. Retained the sorting target `:champ:doc:sort:node:sort`.
  - Follow-up: removed the explicit syntax folder definition as requested; rely on generated `:champ:doc:amp:syntax` rather than retaining the former absolute path. Repository-only annotation checks found no syntax-reference or renamed-topic issues; local links, ASCII, and whitespace checks passed. Renamed topic files to `definition.md` and `relationship.md`, updated links, and recorded reference-oriented singular naming in `AGENTS.md`. External absolute references were not checked.
- [x] Replace outdated architecture and syntax descriptions.
  - README now provides orientation and reference links instead of unfinished syntax and outdated future-feature claims. Historical architecture remains in `misc/`, not reference.
- [x] Correct known reference inaccuracies.
  - Checked source for plan defaults, ranking/display direction, date/worker filters, `fui.zon`, supported WBS levels, own versus descendant cost, and autodef/scope behavior.
  - Documented implementation limitations rather than changing code: exclusive workers, relative-order seeding, unused grove `autodef`/memory-limit fields, and plan-only `--max-order`.
  - Corrected inherited-worker LSP example and the initialization checklist's configuration path.
  - Validation: ASCII, local Markdown links, and whitespace checks passed. Repository-only Markdown/Zig annotation scan reported 26 issues versus 27 in a matching HEAD baseline; no new diagnostic messages, and no issues against new reference pages or preserved targets. Cross-workspace references were not checked.
  - Focused cost/tree/plan-default tests passed. Broader `amp`/`query` filters ran 17 tests: 16 passed; the pre-existing `amp.parse` test expects obsolete `&?proj` WBS syntax and reports a leak on failure. No implementation or test files changed.
- [x] Review remaining reference for loose material.
  - Retained historical notes/proposals in `misc/`, kept the documented daily checklist in `doc/process/`, and removed obsolete README fragments. Unrelated `wbs/` content was not reorganized.
- [x] Update documentation entry points and links.
  - README and `AGENTS.md` link to the new reference homes; LSP links use the neighboring query/configuration pages.

Acceptance: retained claims describe current behavior, proposals are explicitly identified, and moved documentation remains reachable through valid links.

## DONE Complete the AMP and champ &&reference documentation &=story

Outcome: a reader can author annotations and use champ without inferring essential rules from source code.

- [x] Document AMP annotation syntax.
  - Linked `definition.md` to date forms, shifts and parsing limits in `doc/amp/syntax/metadata.md`. Checked `relationship.md` examples for references and wikilinks.
  - `zig build` and `zig build test -Dtest-filter=amp.Date` passed. Temporary Markdown fixtures checked reported dates, aliases, workers, order, WBS, cost and all 11 status pairs with `champ pl` and `champ ch`.
- [x] Document AMP storage mapping and scope.
  - Verified folder and file metadata, aliases, dated and acronym names, heading and bullet scope in a temporary grove. Corrected the Zig example in `doc/amp/syntax/storage.md` after confirming that references after TODO are ignored.
- [x] Document metadata inheritance and aggregation.
  - Added matching results to `doc/amp/syntax/metadata.md` for dates, workers, order, cost, status, WBS and a reference outside the folder. Checked descendant cost accumulation in `Node.aggregate` by source inspection.
  - First Markdown bullet unexpectedly matched the heading's story and cost filters. Documented the observed limitation. Cause and any implementation change remain outside this pass.
  - Both `autodef` and `AMP cost` test filters passed. The example grove had no annotation issues.
- [x] Document champ configuration and defaults.
  - Verified both ZON examples in `doc/champ/config.md` with temporary groves and an isolated home. Checked selection overrides, missing and empty lists, unknown names, worker defaults, extensions and file limits. Corrected the documented selection requirement.
  - LSP implementation requests picked up changes to `fui.zon` and reverted to plan defaults with no `.extra`.
- [x] Document CLI and query behavior.
  - Verified aliases, filters, ranking, reversal and report formats in temporary groves. Updated `doc/champ/cli.md` for check reports, configuration errors and edit order. A stand-in for `hx` recorded the highest-ranked match by default and the lowest with `--reverse` for both plan and search.
  - Documented an unexpected direct worker match in `doc/champ/query.md` alongside the [first-child issue](../../first-child.md). Both `cfg` and `plan defaults` test filters passed.
- [x] Add practical setup and usage examples.
  - Linked the [release walkthrough](../../../doc/champ/start.md) from README and updated the [Helix setup](../../../doc/champ/lsp.md#helix-setup) to use the same scoped configuration.
  - Verified zero issues, default plan, WBS and Done queries in a temporary grove. In an isolated Helix 25.07.1 session, verified workspace search, definition jump, return and an unresolved reference warning that cleared on save. The fresh-agent pilot remains separate.

Acceptance: examples and documented defaults have been checked, essential semantics have one authoritative description, and any unresolved implementation behavior is explicitly identified.

## WIP Provide thin agent onboarding &&instructions &=story

Outcome: agents receive a small entry point with task-specific reading routes instead of a second AMP specification.

- [x] Document agent instruction loading and external access.
  - The [agent checklist](../../../doc/process/agent.md) links the OpenAI and Atlassian guides. Codex CLI 0.180.0 help confirms that `--add-dir` grants writes. The profile example has not been applied.
  - Rovo Dev CLI requested authentication before showing run help. External read access and automatic loading remain untested. No read-only sibling-directory option was verified for Rovo Dev.
- [x] Document the explicit agent startup request.
  - The checklist starts read-only and shows how to specify approved edits and checks. Both tools still need fresh-session trials.
- [/] Create repository `AGENTS.md`.
  - Provide orientation and reading routes for editing AMP, using champ, and changing champ itself.
  - [x] Create bootstrap `AGENTS.md`
  - [ ] Review and finalize `AGENTS.md`.
    - Incorporate the documentation rework and pilot feedback before closing the epic.
- [x] Add agent working rules.
  - Retained identifier preservation, local conventions and approval boundaries in `AGENTS.md`. Linked the checklist from there and the README.
- [x] Link verified validation commands.
  - The checklist links the champ build and test commands and scoped configuration. It separates documentation checks from implementation tests.
- [x] Document shared AMP guidance across workspaces.
  - Use the common champ checkout for references and the working repository for local rules. Report blocked reads. Other workspaces remain outside the permitted edits.
- [x] Document nested work-item handoff.
  - Keep decisions and validation under the relevant task. Condense completed work without losing unresolved questions or approval constraints.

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
