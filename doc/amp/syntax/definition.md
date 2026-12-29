# Definitions and annotation syntax

AMP paths use colon-separated components. An initial `:` makes the path absolute; otherwise a definition is relative to its enclosing AMP context. Names match without ASCII case distinctions.

| Form | Meaning |
| --- | --- |
| `&&release` | Define a relative name |
| `&&:project:release` | Define an absolute path |
| `&release` | Reference a definition |
| `&:project:release` | Reference an absolute path |
| `&release&` | Reference with reversed relationship direction |
| `&&@alex` | Define a worker |
| `&&@:person:alex` | Define a worker at an absolute path |
| `&@alex` | Assign a worker and reference a worker definition |
| `&@:person:alex` | Assign a worker using an absolute reference |

Prefer [autodef](storage.md) for entities already named by their folder or filename. Use explicit definitions for named sections or compatibility aliases, not as redundant file headings.

## Aliases

A generated file definition remains canonical when definitions appear on its opening line: those definitions supply alternate names for the same node. Absolute definitions elsewhere in the contiguous opening paragraph can also supply aliases. The placement rules are described in [storage](storage.md).

Without a generated file definition, the first explicit definition provides the enclosing context for nested relative definitions. Do not assume arbitrary later definitions anywhere in a file are aliases of that first node.

For example, with folder/file autodef enabled, an opening line in `project/10-report.md` can be:

```text
&&summary &&:archive:report &&old:report
```

The file node is available as `:project:report`, `:project:summary`, `:archive:report`, and `:project:old:report`. These aliases can also prefix descendants. Conflicting claims produce alias-collision diagnostics rather than silently merging explicit entities.

## Metadata tokens

| Form | Meaning |
| --- | --- |
| `&=story` | WBS level |
| `&#10` | Absolute order |
| `&#+5` or `&#-5` | Invalid [signed order](metadata.md#order) |
| `&^#10` | Exclusive absolute order |
| `&2026-12-22` | [Date and shifts](metadata.md#dates) |
| `&$1d5h` | Estimated cost, 13 hours |
| `&todo` | Status in lower-case ampersand form |

See [metadata](metadata.md) for values and field-specific aggregation. Query selectors omit the leading ampersand and are a separate [champ language](../../champ/query.md).

## Status markers

Use square-bracket status markers on bullets, and uppercase keywords on headings:

```text
# TODO Deliver a release &=epic
- [/] Prepare the package.
- [?] Which platforms should be included?
- [ ] Run the approved checks.
- [x] Record the requirements.
```

| Status | Bullet marker | Heading keyword |
| --- | --- | --- |
| Todo | `[ ]` | `TODO` |
| Go | `[*]` | `GO` |
| WIP | `[/]` | `WIP` |
| Done | `[x]` | `DONE` |
| Question | `[?]` | `QUESTION` |
| Info | `[i]` | `INFO` |
| Blocked | `[!]` | `BLOCKED` |
| Forward | `[>]` | `FORWARD` |
| Planned | `[<]` | `PLANNED` |
| Canceled | `[-]` | `CANCELED` |
| Assigned | `[@]` | `ASSIGNED` |

A status marker alone does not supply a WBS level. The authoring convention omits `&=task` on short task bullets, but that does not make them match a WBS-presence query.

## Literal examples

In Markdown, use backtick code spans or fenced code blocks for examples that must not become live annotations. Ordinary annotation tokens are interpreted in their source context; punctuation and token boundaries are handled by the parser, not by a general rule that every ampersand runs to the next space.

Implementation references: `src/amp/parse.zig`, `Status.zig`, `Path.zig`, and `src/mero/forest.zig`.
