# References and relationships

An ordinary reference makes its target an ancestor of the referencing node. A trailing ampersand reverses that direction:

```text
Task A is part of &release
Task A is used by &release&
```

The first makes `release` an ancestor of Task A. The second makes Task A an ancestor of `release`. These are information relationships, not merely an execution sequence or a promise of topological scheduling.

## Reference matching

Ampersand references use colons. A relative reference may omit intermediate components: `&a:b` can match `:a:v1:b`. An absolute reference starts with `&:` and constrains matching to the absolute path.

Wikilinks use slashes, not colons, between components:

```text
[[project/report]]
[[/project/report]]
[[report]]
```

The leading slash makes a wikilink absolute. A colon inside a wikilink component is literal content, not its path separator.

Matching considers aliases. Ordinary name/path matches are attempted before partial alias-prefix fallbacks. For example, an alias `:person:fly:zeng` can also let `&fly` or `&person:fly` resolve to its target.

Candidates prefer definitions in the reference's grove, then non-implicit definitions, then the better path fit. Tied candidates produce an ambiguity diagnostic. Current aggregation uses the first tied candidate; an LSP reference listing can show all tied candidates. Add enough path context to disambiguate important relationships.

Worker references such as `&@alex` look for definitions marked as workers; an ordinary definition with the same spelling is not equivalent to `&&@alex`.

## Synonyms for generated definitions

If two generated paths name the same entity, add an absolute alias in the opening paragraph of the file whose generated definition should be canonical. For example, in `company/KORG.md`:

```text
&&:auro:korg
```

When `:auro:korg` is a generated definition, references count it and `:company:korg` as one candidate for `&korg`. Both absolute references resolve to the company node. This does not move descendants from the original path: `&:auro:korg:liveextreme` still refers to the descendant there.

An alias to an unoccupied absolute path can prefix descendants. An occupied explicit definition or a conflicting synonym claim still produces an alias collision.

## Direct and transitive ancestors

Direct links come from immediate AMP path parents, enclosing AMP source nodes, and resolved references. For example, `:app:malle` is a direct ancestor of `:app:malle:deploy`. A resolved `&:release` on `deploy` makes `:release` another direct ancestor.

Transitive aggregation follows these links. `deploy` reaches `:app` through `:app:malle`. An ancestor reached both directly and indirectly is recorded once as direct. A query restricted to direct ancestors therefore differs from an ordinary transitive [champ path query](../../champ/query.md).

See [metadata](metadata.md) for which fields follow ancestors and which remain local.

Implementation references: `src/amp/Tree.zig` (`ReferenceIndex`, `resolveCandidates`, `addAncestralDependencies`, and `aggregateDependencies`) and `src/mero/forest.zig` (`resolveAmps`).
