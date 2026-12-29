# TODO Prevent heading metadata from leaking into the first child &=story

A heading's WBS and cost currently appear as direct metadata on its first bullet. Swapping the bullets moves the extra match. A blank line after the heading does not prevent it.

```markdown
# WIP Prepare &&release &=story &$2
- [ ] First
- [ ] Second
```

- [ ] Reproduce the first-child leak in regression tests.
  - Check both bullet orders, with and without a blank line. Include a child with its own WBS and cost.
- [ ] Fix metadata transfer during AMP tree construction.
  - Trace the copy and reset of parent metadata in `src/mero/forest.zig` (`createDefs`). Distinguish pending folder and file metadata from values already attached to a node.
  - Preserve opening-paragraph scope, autodef, aliases and field-specific ancestor aggregation.
- [ ] Verify query results and cost totals after the fix.
  - Update the [worked example](../doc/amp/syntax/metadata.md#worked-example) and remove the obsolete limitation once verified.

Acceptance: for the fixture above, only the heading matches `champ pl release '=story'` and `champ pl release '$2'`. Both bullets remain Todo. The heading contributes two hours exactly once to its ancestors. Explicit child metadata stays on that child.
