&&syntax

# Definition
## Absolute
- `&&:a`
- `&&:a:b:c`
## Relative
- `&&b`
- `&&b:c`
## Synonym
- `&&:a &&synonym`
	- First definition will be used for relative path building

With `&.autodef:from_file`, the filename stem supplies the canonical name after removing any leading number followed by a hyphen, such as `10-`. Definitions on the opening line are aliases for that file node. With folder autodef also enabled, if `project/10-report.md` starts with `&&summary &&:archive:report &&old:report`, the same node is available as `:project:report`, `:project:summary`, `:archive:report`, and `:project:old:report`. These paths can also be used as prefixes for descendants. Champ reports a collision if an alias would claim a path already used by another node.

With `&.autodef:from_acronym`, a nonempty name in parentheses at the end of the filename stem supplies the canonical name, regardless of capitalization. For example, `Hyper Text Transport Protocol (Http2).md` becomes `http2`. Enable `&.autodef:from_file` as well to fall back to the filename stem when there is no trailing parenthesized name.

A reference can end at an intermediate component of a path alias. With an alias at `:person:fly:zeng`, both `&fly` and `&person:fly` can resolve to its target. Champ tries ordinary reference matches first, then checks alias prefixes.

## Synonyms for generated definitions

If two generated paths name the same entity, add an absolute alias in the opening paragraph of the file whose autodef should be canonical. For example, put this in `company/KORG.md`.

```text
&&:auro:korg
```

When `:auro:korg` is an autodef, Champ counts it and `:company:korg` as one candidate for `&korg`. Both absolute references resolve to the company node. The synonym applies to the node itself. For example, `&:auro:korg:liveextreme` still refers to a descendant under the original path.

An absolute alias to an available path still works as a prefix for descendants. An occupied explicit definition or a conflicting synonym claim still produces an alias collision.

## Workers
- `&&@lander` marks the defined node as a worker at its normal relative path.
- Use `&&@:person:lander` to define a worker at an absolute path.
- `&@lander` assigns Lander as a worker and looks for definitions marked as workers. Use `&@:person:lander` to select an exact worker path.

# Dependencies
- Resolving these references support partial matches
	- `&a:b` matches with `&&a:v1:b`

Wikilink references use slashes between path parts, as in `[[project/report]]`. Use a leading slash for an absolute path, as in `[[/project/report]]`. Single-part wikilinks such as `[[report]]` still work. Ampersand references use colons.

## Is part of
- `TaskA is part of &b`
## Is used by
- `TaskA is used by &b&`

## Direct and indirect ancestors

A direct ancestor is an AMP node one link away. Champ adds direct links from the immediate parent in the AMP path tree, from enclosing AMP nodes in the source structure, and from resolved dependency references. For example, `:app:malle` is a direct ancestor of `:app:malle:deploy`. If `deploy` contains a resolved `&:release` reference, `:release` is also a direct ancestor. The trailing `&` reverses the direction of the link.

During dependency aggregation, Champ follows these links transitively. An indirect ancestor is reached through at least one intermediate node and has no direct link to the starting node. For example, `deploy` reaches `:app` through `:app:malle`. If `deploy` also links directly to `:app`, Champ records `:app` once as a direct ancestor.
