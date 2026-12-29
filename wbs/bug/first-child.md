# DONE Prevent heading metadata from leaking into the first child &=story

A heading's WBS and cost previously appeared as direct metadata on its first bullet. Swapping the bullets moved the extra match. A blank line after the heading did not prevent it.

```markdown
# WIP Prepare &&release &=story &$2
- [ ] First
- [ ] Second
```

- [x] Reproduce the first-child leak in regression tests.
  - The regression in `src/mero/forest.zig` failed before the fix and passes both bullet orders, with and without a blank line and with and without explicit child WBS and cost.
- [x] Fix metadata transfer during AMP tree construction.
  - `createDefs` now keeps metadata local to each source node and applies it once. Only the pending folder definition moves through the metadata file to its opening paragraph.
  - Verified opening-paragraph scope, autodef, both report aliases and field-specific aggregation with the worked example.
  - Simplified processing by removing the duplicate metadata update in `addAutodef`.
- [x] Verify query results and cost totals after the fix.
  - Updated the worked example from &syntax:metadata and the direct worker example in `doc/champ/query.md`. Both fixture queries matched only the heading. Both bullets remained Todo. Ancestor totals were two hours, or five with a three-hour child.
  - Build and focused tests passed. The full suite reproduced the existing `amp.parse` failure and leak on HEAD. Repository-only `champ ch` retained 26 existing issues.

Acceptance: for the fixture above, only the heading matches `champ pl release '=story'` and `champ pl release '$2'`. Both bullets remain Todo. The heading contributes two hours exactly once to its ancestors. Explicit child metadata stays on that child.
