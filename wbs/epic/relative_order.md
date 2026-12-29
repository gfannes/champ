# TODO Design relative order for AMP &=epic &#100

The &bug:relative-order exposed inconsistent results. Under a parent with `&#10`, a child with `&#+5` got order 5. Its own child with `&#10` got 15. `Node.updateMeta` treated the local offset as a candidate minimum, while `Node.aggregate` added it to descendants' orders.

Champ now rejects signed &syntax:metadata:order. Keep that behavior until a replacement is agreed.

- [ ] Collect examples where absolute and exclusive orders are insufficient.
- [?] What should a relative order be relative to?
  - Consider a missing base, multiple ancestors and references to other nodes.
- [?] How should an offset affect descendants?
  - Compare nested offsets, a new absolute order and an exclusive order. Include the three-node example above.
- [ ] Document the agreed behavior and expected results for each example.

Acceptance requires a decision on whether to support relative order and examples that explain how to rank each affected node.
