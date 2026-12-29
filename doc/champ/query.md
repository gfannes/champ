# Champ query language

Queries filter AMP nodes by paths and metadata. CLI commands accept query parts as separate arguments; LSP workspace search accepts space-separated text. Quote shell metacharacters, for example `champ plan 'project' '#10'`.

All path and numeric-metadata filters must match. Multiple status selectors are alternatives; multiple worker selectors are alternatives. Grove selection limits the indexed data before query evaluation.

## Path

- Components are separated by `:` and match complete names without ASCII case distinctions.
- A relative mask such as `app:deploy` can start within a path and skip intermediate components, in order.
- An absolute mask such as `:app:deploy` must match consecutive components from the root; the path may continue after the mask.
- A normal mask checks the node's path, aliases, and direct/transitive ancestors. Each mask must match a single path, but different masks can match different paths.
- Prefix `^` checks only direct ancestors, not the node itself or indirect ancestors: `^:app:malle`.
- Prefix `~` enables fuzzy name matching: `~ymaha` or `~:app`. Put prefixes in the order `^`, `~`, `:`, as in `^~:app:malle`.

A bare `~` is a status selector, not an empty fuzzy mask. Query matching is distinct from [AMP reference resolution](../amp/syntax/relationship.md).

## Metadata

### Status

The shared query engine includes nodes with and without a status when no status selector is supplied. **Plan adds its own default**: Todo, Go, WIP, Question, and Blocked. Search and workspace-symbol queries do not add that plan default. Explicit selectors replace the default.

| Status | Selectors |
| --- | --- |
| Todo | `\`, `[ ]` |
| Go | `*`, `[*]` |
| WIP | `/`, `[/]` |
| Question | `?`, `[?]` |
| Blocked | `!`, `[!]` |
| Forward | `>`, `[>]` |
| Planned | `<`, `[<]` |
| Canceled | `-`, `[-]` |
| Done | `[x]` |
| Info | `[i]` |
| Assigned | `[@]` |

Use `.` for any present status and a standalone `~` for no status. Combine them as separate parts (`'.' '~'`) to include both. Quote a literal backslash, as in `champ plan '\'`. Compact selectors such as `'/?!'` combine statuses.

### Order, WBS, and cost

| Selector | Matches |
| --- | --- |
| `#` | Nodes with their own order metadata |
| `#10` | Own declared order at least 10, not effective inherited order |
| `=` | Nodes with their own WBS label |
| `=story` | Story or larger labelled WBS levels |
| `$` | Nodes with their own cost metadata |
| `$13` or `$1d5h` | Accumulated direct cost at least 13 hours, not descendant cost |

The WBS order is Task, Story, Epic, Area, Project, Program, Portfolio. A plain status-marked bullet is not automatically WBS-labelled. Thus `champ pl '='` is not a complete task inventory.

Cost units and other annotation values are defined in [AMP metadata](../amp/syntax/metadata.md). Numeric selectors set minimums; plan's `--max-order` separately limits effective order from above. Search currently ignores that option.

### Worker

Without a worker selector, unassigned nodes match, as do nodes assigned directly or through ancestors to `default_worker`. With no configured default worker, only unassigned nodes match.

| Selector | Matches |
| --- | --- |
| `@` | Any direct or inherited assignment |
| `@alex` | Direct or inherited assignment to Alex's worker name `alex` |
| `@@` | Any direct assignment |
| `@@alex` | Direct assignment to `alex` |

Worker selectors are alternatives and compare assignment names case-sensitively. For example, `@alex @@sam` matches inherited/direct `alex` or direct `sam`. Explicit worker selectors do not automatically retain unassigned nodes. With no worker metadata container at all, explicit worker selectors do not match that node.

**First-child limitation.** In Markdown, the first nested bullet can match a direct metadata filter even when only its parent carries the annotation. For example, with `&@alex` on a parent bullet and two unassigned child bullets, `@alex` matched all three, while `@@alex` matched the parent and first child. Check the source before concluding that the child explicitly assigns a worker. See the [WBS and cost example](../amp/syntax/metadata.md#worked-example) for the same issue.

### Date

A date part such as `2026-12-22` sets an inclusive cutoff against the earliest effective AMP date. Undated nodes remain eligible. The default cutoff is today; multiple date parts use the earliest supplied date.

Changing status, path, or worker selectors does not disable date filtering. A missing result therefore does not prove a task is absent.

## Result order

### Ranking &&:champ:doc:sort:node:sort

Ranking compares these groups first, from highest to lowest priority:

1. WIP nodes, plus Questions and Blockers with a WIP ancestor.
2. Todo, Go, and other Questions or Blockers.
3. Remaining statuses and statusless nodes.

The ancestor search includes source/path parents and transitive reference relationships. Within a group, lower effective order ranks first; at equal order, undated nodes rank first, then dates from oldest to newest. Fuzzy score breaks otherwise equal query ranks.

The explicit ranking definition preserves the former sorting reference target used by source comments.

### Display direction

CLI plan/search output is lowest-to-highest priority by default; `--reverse` displays highest first. This presentation direction is distinct from the ranking comparator above. File headings group adjacent results, not every result for a file globally; the same file can appear more than once. LSP references and plan navigation use highest-priority-first order.

Implementation references: `src/qry.zig`, `src/app/plan.zig`, `src/app/search.zig`, and `src/app.zig`.
