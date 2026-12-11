# &&Query language

A query language is used to filter the amp.Nodes. A query consists of different parts, typically provided via CLI or LSP arguments. Each such part can either refer to the Path of an amp.Node, or its Metadata.

Path and metadata filters must all match. Multiple status selectors are alternatives, and multiple worker selectors are alternatives.

## Path

- A Path mask contains elements separated by `:` and matches the node’s own AMP path or the AMP path of any direct or indirect ancestor. Each mask must match a single path. Different masks in the same query can match different paths.
- Prefix a mask with `^` to check only direct ancestors. For example, `^:app:malle` matches a direct ancestor whose path starts with `:app:malle`. Put `^` before any other prefix, as in `^~:app:malle`.
- Matching can be absolute or relative
	- An absolute Path mask starts with a `:`. The elements must match consecutive components starting at the root. The node’s path can continue beyond the mask.
	- A relative Path mask starts with a non-`:`. The first element can match somewhere in the middle of an amp.Path and subsequent elements can skip other elements of the amp.Path as well. Matching must be in-order though.
- By default, each element of a Path mask must match 100%. Prefix the mask with `~` to allow fuzzy matching. For an absolute fuzzy mask, use `~:path`.

## Metadata

### Status
Without a status selector, the query includes nodes with and without status metadata. Explicit selectors match any of the selected statuses. Use `.` for any present status and a standalone `~` for nodes without status metadata. To pass a literal backslash to a shell, quote it, as in `champ plan '\'`.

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
### Order
- A query part that starts with a `#` filters on Order Metadata. 
	- Without actual order, only amp.Nodes with a self.Order are retained
	- When an order is specified, only amp.Nodes with a self.Order >= the order are retained
### Wbs
- A query part that starts with a `=` filters on Wbs Metadata.
	- Without actual wbs, only amp.Nodes with a self-Wbs are retained
	- When a wbs is specified, only amp.Nodes with a self.Wbs >= the wbs are retained
### Worker
Without a worker selector, a query includes unassigned nodes and nodes assigned to the configured `default_worker`, directly or through inheritance. If no default worker is configured, only unassigned nodes match.

| Selector | Matches nodes with |
| --- | --- |
| `@` | Any direct or inherited worker assignment |
| `@<worker>` | A direct or inherited assignment to the named worker |
| `@@` | Any direct worker assignment |
| `@@<worker>` | A direct assignment to the named worker |

A node matches when it satisfies any worker selector. For example, `@alice @@bob` matches nodes assigned to Alice directly or through inheritance, or assigned directly to Bob.

### Date
- A query part that has the Date format filters on Date Metadata.
	- Nodes dated on or before that date and undated nodes are retained
	- By default, the today date is used
### Cost
- A query part that starts with a `$` filters on Cost Metadata.
	- Without actual cost, only amp.Nodes with a self-Cost are retained
	- When a cost is specified, only amp.Nodes with a self.Cost >= the cost are retained
- A plain integer means hours. Duration components use `h`, `d`, `w`, or `m` and can be joined without spaces. For example, `$13`, `$13h`, and `$1d5h` are equivalent.
- A day is 8 hours, a week is 5 workdays, and a month is 4 workweeks. The same syntax applies to AMP annotations such as `&$1d5h`.


## Result order

WIP nodes and Questions or Blockers with a WIP ancestor come first. The ancestor search includes both path parents and transitive dependencies. Todo, Go, and other Questions or Blockers come next, followed by the remaining matches.

Within each group, results sort by effective Order, lowest first. At equal Order, undated nodes come first, followed by dates from oldest to newest.
