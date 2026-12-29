# Metadata values and aggregation

Metadata is attached to AMP nodes from their source context. File-opening and folder metadata can have wider placement scope than an ordinary bullet. After nodes and relationships are built, aggregation follows ancestors; fields do not all use the same rule.

## Field behavior

| Field | Current behavior |
| --- | --- |
| Status | Attached to the node; ancestor status is not copied into it |
| WBS | Attached to the node; not inferred from a status or copied from ancestors |
| Workers | Direct assignments plus unique worker names from ancestors |
| Order | Effective minimum absolute order plus relative offsets, subject to exclusive-order locking |
| Date | Earliest attached or ancestor date |
| Cost | Direct cost accumulated on the node; descendant costs tracked separately on ancestors |

When several metadata sources update one node, scalar metadata slots retain the first non-null value. Direct cost contributions and date/order bookkeeping have separate accumulation rules. Do not assume that writing a second scalar token always creates a second independent value.

## Worked example

In the [report example](storage.md#worked-example), all four bullets remain Todo under the WIP heading. All have effective date 2026-02-01, including Draft with its later April date. All match `@alex` through the folder. Only Draft also matches `@@sam` through its direct assignment.

| Bullet | Effective order | Reason |
| --- | --- | --- |
| Plain | 10 | The file's 10 is lower than the folder's 20. |
| Draft | 10 | The same minimum applies. |
| Publish | 30 | The exclusive order locks out both ancestor values. |
| Offset | 5 | The direct relative value seeds the minimum. See [order](#order). |

A separate Todo outside `team` that references `&release` also gets order 10, the February date and worker `alex` through the reference.

**Markdown limitation.** In this example, champ also matches Plain, the first bullet, for both `=story` and `$2` even though only the heading declares those values. Moving Draft to first place moves the story match to Draft. A blank line after the heading did not prevent the story match in a separate check. This behavior is specific to the observed source layout. The ancestor aggregation code does not copy WBS or direct cost. Check the first bullet when interpreting results.

Draft has a direct cost of three hours. With a cutoff of `2099-12-31`, `champ pl release @alex '$3' 2099-12-31` returns only Draft in this example. The heading's two hours and its descendants' estimates are kept separate.

## WBS

The implemented levels, from smallest to largest, are:

```text
task, story, epic, area, project, program, portfolio
```

Use tokens such as `&=story`. A TODO bullet without WBS metadata remains a task by authoring convention, but does not acquire `&=task` automatically. Champ's `=story` query matches Story and larger explicitly labelled levels; see [queries](../../champ/query.md).

## Workers

Use `&@alex` to assign a worker and `&&@alex` to define that worker. An absolute worker reference selects a specific definition, but the assignment name used for filtering is the final path component. Worker-name comparisons for filtering are case-sensitive.

Workers from ancestors are appended uniquely by name; direct assignments are tracked separately for champ's `@@` selectors. Do not rely on exclusive-worker inheritance: the parser accepts `&^@alex`, but `Meta.appendWorker` does not preserve its exclusivity flag. This is a current implementation limitation, not supported replacement semantics.

## Order

`&#10` supplies an absolute order; `&#+5` and `&#-5` supply signed relative offsets. Aggregation adds relative offsets and takes the minimum absolute order it encounters. `&^#10` locks further absolute-order inheritance; it does not stop relative offsets. Relative and exclusive order cannot be combined in one token.

Effective order uses saturating addition of the accumulated offset and absolute minimum. With no order, the minimum starts at the largest signed 32-bit value. Multiple competing exclusive orders depend on ancestor traversal; do not use them to imply a documented nearest-parent override.

Current implementation caveat: `Node.updateMeta` seeds `order_min` from direct order values, including relative ones, while ancestor aggregation also adds relative offsets. Do not assume a local offset without an absolute base behaves like an ordinary zero-based priority. Resolve intended behavior before depending on such cases.

Order is metadata, not an execution dependency. Champ's status tiers and display direction are described in [result ordering](../../champ/query.md#result-order), not by the unimplemented model in `misc/priority.md`.

## Dates

Use `&2026-12-22` for an unambiguous calendar day. Every date needs a year of at least 1970. A lowercase `y` introduces a year number. Values below 100 count from 2000.

| Form | Equivalent annotations | Result |
| --- | --- | --- |
| Year | `&2026`, `&y2026`, `&y26` | 2026-01-01 |
| Month | `&2026-2`, `&202602` | 2026-02-01 |
| Day | `&2026-12-22`, `&20261222` | 2026-12-22 |
| Quarter | `&y26q2`, `&2026q2` | 2026-04-01 |
| Week | `&y26w2`, `&2026-w2` | 2026-01-05 |

Hyphenated months and days can use one or two digits, as in `&2026-1-2`. Use two digits each in compact dates. Check the day yourself. The parser accepts overflow, so `&2026-02-31` becomes 2026-03-03.

Quarters `q1` through `q4` start on the first day of January, April, July and October. Weeks use AMP numbering. Week 1 starts on January 1, week 2 on the first Monday strictly after January 1, and each subsequent week seven days later. The parser accepts weeks 1 through 53. For example, `&2026w1` gives 2026-01-01 and `&2026w53` gives 2026-12-28.

### Date shifts

Append one sign, integer and lowercase unit to a full date. For example, `&2026-12-22-1w` gives 2026-12-15 and `&2026-02-03+10d` gives 2026-02-13. A shift cannot go before 1970-01-01.

Shifts use fixed day counts. The units are `d` (1), `w` (7), `m` (30), `q` (90) and `y` (365). Thus `&2026-01-01+1m` gives 2026-01-31 and `&2024-01-01+1y` gives 2024-12-31.

### Parsing limits

- In Markdown, `&2026/2/3` supplies no date even though the underlying date parser supports slash separators.
- Use the four-digit year without `y` for hyphenated calendar dates. Champ treats `&y26-2-3` as a reference.
- Shifts on abbreviated dates are inconsistent. For example, `&202602-1d` gives 2026-01-31, while `&2026-02-1w`, `&2026q2-1m` and `&2026w2+1q` become references.

### File and ancestor dates

A recognizable date in a file path can also supply file-level date metadata. The path scanner accepts trailing text and skips bare four-digit years.

Aggregation retains the earliest date from the node and its ancestors. It is not necessarily a deadline inherited from the closest parent. Champ uses this effective date for its query cutoff; undated nodes remain eligible.

## Cost

Costs use integer hours or joined duration components:

```text
&$13
&$13h
&$1d5h
```

These all mean 13 hours. A day is 8 hours, a week 5 workdays, and a month 4 workweeks. Negative or fractional estimates are not supported.

Direct contributions accumulate into `my_cost`. Each node's direct cost also contributes to its transitive ancestors' `child_costs`; descendant cost is not copied into their own direct estimate. A champ cost filter checks direct cost, not the combined total.

## Status and active work

A parent's WIP status does not change a child's own TODO status. Champ can nevertheless rank Questions and Blockers under WIP ancestors as active. Do not confuse that ranking rule with status inheritance.

Implementation references: `src/amp/Meta.zig`, `Node.zig`, `Wbs.zig`, `Date.zig`, `Cost.zig`, and `Tree.zig` (`aggregateData`).
