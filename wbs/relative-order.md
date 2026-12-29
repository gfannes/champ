# TODO Check relative order usage and remove support if unused &=story

Under an absolute order of `&#10`, a child with `&#+5` currently gets order 5. Its own child with `&#10` gets 15. Local and ancestor offsets follow different paths in `Node.updateMeta` and `Node.aggregate`.

- [ ] Inventory live relative order annotations.
  - Check positive and negative offsets in authorized AMP groves, including source comments. Distinguish live usage from tests, examples, proposals and literal text.
  - Record coverage, exclusions and evidence. A plan query can miss filtered work. An inaccessible grove leaves usage there unknown.
- [ ] Remove relative order support if the inventory confirms no use.
  - Cover parsing, aggregation, diagnostics, tests and [order documentation](../doc/amp/syntax/metadata.md#order). Preserve absolute and exclusive absolute order.
  - Test that signed offsets cannot silently become absolute orders.
- [?] If live offsets exist, how should they be handled?
  - Preserve support pending a decision. Review real examples before choosing corrected semantics or migration, including offsets without an absolute base.

Acceptance: the inventory establishes whether removal is justified. If unused, tests confirm removal and unchanged absolute ordering. If used, record the affected cases and obtain a decision before changing behavior. Incomplete coverage cannot establish non-use.
