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

A date such as `&2026-12-22` supplies calendar metadata. The parser also accepts year-only and supported abbreviated/relative date forms; the full form is the least ambiguous choice for durable examples. A recognizable date in a filename/path can supply file-level date metadata.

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
