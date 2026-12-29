# TODO Parse the full source comment line after a leading AMP marker &=story

Keep the initial restriction to avoid treating C++ references in commented-out code as AMP. Today champ misses `&project` after `TODO` or prose. Once the first marker establishes intent, recognize all AMP markers throughout that comment line.

- [ ] Test leading markers and unmarked source comments.
  - After the comment delimiter and optional whitespace, accept an AMP marker beginning with `&` or a recognized uppercase status keyword such as `TODO` or `WIP`.
  - Cover markers separated by prose, inline comments after code and consecutive lines. Check that the next line starts independently.
- [ ] Parse all markers on qualifying comment lines.
  - Review `pop_nonmd_code_comment_text` in `src/mero/Parser.zig`. Preserve language-specific comment recognition, source positions and ordinary AMP token boundaries.
- [ ] Verify discovery and diagnostics for source comments.
  - Update the [source comment examples](../doc/amp/syntax/storage.md#markdown-and-source-comments) after verifying the behavior.

Acceptance: with `project` defined, each of the first two comments below produces a Todo linked to `project` with order 10. The remaining lines contribute no AMP markers or unresolved references.

```cpp
// TODO Implement &project with order &#10
// &project TODO Implement with order &#10
// const Widget &value = current;
// Ordinary prose mentioning &project and TODO
```

Replacing either live reference with an undefined name produces a diagnostic at that reference. A leading marker on one line never enables parsing on the next.
