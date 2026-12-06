# &&Query language

A query language is used to filter the amp.Nodes. A query consists of different parts, typically provided via CLI or LSP arguments. Each such part can either refer to the Path of an amp.Node, or its Metadata.

## Path

- An a Path mask is provided: different elements separated with a `:`.
- Matching can be absolute or relative
	- An absolute Path mask starts with a `:`. Each element must match, starting from the root and there can be no missing elements.
	- A relative Path mask starts with a non-`:`. The first element can match somewhere in the middle of an amp.Path and subsequent elements can skip other elements of the amp.Path as well. Matching must be in-order though.
- By default, each element of a Path mask must match 100%. Only when the Path mask starts with a `~` can the match be fuzzy (cfr. current implementation).

## Metadata

### Status
- A query part that starts with any of `.*/?!><-` or `[<status symbol>]` filters on Status Metadata.
	- `.` indicates Todo
### Order
- A query part that starts with a `#` filters on Order Metadata. 
	- Without actual order, only amp.Nodes with a self.Order are retained
	- When an order is specified, only amp.Nodes with a self.Order >= the order are retained
### Wbs
- A query part that starts with a `=` filters on Wbs Metadata.
	- Without actual wbs, only amp.Nodes with a self-Wbs are retained
	- When a wbs is specified, only amp.Nodes with a self.Wbs >= the wbs are retained
### Worker
- A query part that starts with a `@` filters on Worker Metadata.
	- Without actual worker, only amp.Nodes with a self-Worker are retained
	- When a worker is specified, only amp.Nodes with a self.Worker >= the order are retained
### Date
- A query part that has the Date format filters on Date Metadata.
	- Only amp.Nodes upto that Date are retained
	- By default, the today date is used
### Cost
- A query part that starts with a `$` filters on Cost Metadata.
	- Without actual cost, only amp.Nodes with a self-Cost are retained
	- When a cost is specified, only amp.Nodes with a self.Cost >= the cost are retained
