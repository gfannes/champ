# Filesystem mapping, autodef, and scope

AMP names and relationships depend on both annotations and source structure. A folder, file, heading, bullet, or annotated paragraph can contribute a node; not every line must have an explicit name. Unnamed annotated nodes still carry metadata and source locations.

## Folder metadata

A folder's `&.md` is processed before its other files and subfolders. Its opening paragraph can define the folder's AMP context and attach metadata at folder scope. Definitions on headings or bullets are ordinary nested content, not replacements for the folder definition.

For example, a workspace root can contain:

```text
&&:example &.autodef:from_folder &.autodef:from_file
```

This establishes an absolute root and enables generated definitions beneath it. The directives apply through the folder subtree. Current directives enable a source of names; do not assume a `:false` suffix disables it.

## Generated names

| Folder annotation | Effect |
| --- | --- |
| `&.autodef:from_folder` | Generate definitions from child folder names |
| `&.autodef:from_file` | Generate definitions from filename stems |
| `&.autodef:from_acronym` | Prefer a nonempty trailing parenthesized name in the filename stem |

`&.md` is the folder metadata file, not a separately generated file name. These folder annotations belong in `&.md`; placing them in an ordinary file is reported as invalid configuration.

With file autodef, `10-report.md` supplies `report`: a leading integer followed by a hyphen is removed. Valid dated daily-note stems such as `2026-12-22` keep their year so notes from different years remain distinct.

With acronym autodef, `Hyper Text Transport Protocol (Http2).md` supplies `Http2`, matched without ASCII case distinctions. Enable file autodef as well for a filename-stem fallback when no trailing parenthesized name exists.

A recognizable date in a file path also supplies file-level date metadata; this does not require the filename to be an explicit annotation. See [metadata](metadata.md).

## Opening paragraphs and file scope

An ordinary file can obtain its AMP context from its generated name or an explicit opening definition. Opening paragraph metadata can have file scope; it is not equivalent to metadata on a later task bullet. A leading heading or bullet is not an opening paragraph.

When a file has a generated definition:

- Definitions on its opening source line are aliases for the file node.
- Absolute definitions in the contiguous opening paragraph can also alias that node.
- Later relative definitions name nested content instead of renaming the file.

A folder's opening metadata can replace its pending generated folder definition. Preserve intentional explicit roots and aliases when restructuring; do not remove them solely because their spelling resembles a folder name.

### Worked example

With the root directives above, define workers in separate bullets in the root `&.md` using `- &&@alex` and `- &&@sam`. Put this opening line in `team/&.md`:

```text
&#20 &2026-03-01 &@alex
```

In `team/10-report.md`, keep the first two lines together:

```text
&&summary &#10
&&:archive:report &2026-02-01

# WIP Prepare &&release &=story &$2
- [ ] Plain
- [ ] Draft &2026-04-01 &$3 &@sam
- [ ] Publish &^#30
- [ ] Offset &#+5
```

The generated file path is `:example:team:report`. Both `:example:team:summary` and `:archive:report` name that file. The heading defines `:example:team:report:release`. A sibling file in `team` with only a plain Todo bullet gets the folder's order 20 and March date. The report's opening paragraph supplies order 10 and the earlier February date to its tasks. See the [aggregation results](metadata.md#worked-example).

A leading bullet with `&#7` affects that bullet and its descendants. A sibling bullet still gets order 20. Likewise, a leading heading with `&#8` affects its section. The next heading at the same level starts a separate section.

## Markdown and source comments

Markdown headings establish section nesting; indentation establishes nested bullets. Annotated content gets its enclosing source and AMP contexts. Definitions and resolved references add relationships on top of that structure.

Backtick code and formula terms are not ordinary live annotation terms. Keep illustrative AMP examples in code spans or fenced blocks.

Champ reads AMP in a source line comment when the first token after the delimiter and optional whitespace is an AMP annotation or a recognized uppercase status keyword. Later markers can follow prose on that line. Each new line needs its own leading marker.

With a visible `&&project` definition, both comments below create a Todo linked to `project` with order 10.

```zig
// TODO Implement &project with order &#10
// &project TODO Implement with order &#10
```

Champ ignores markers in comments that start with ordinary prose or commented-out code, such as `// See &project` and `// const Widget &value = current;`.

Comment recognition is language-specific. Do not assume arbitrary block-comment forms work. File loading and supported extensions are champ concerns. See [configuration](../../champ/config.md).

## Restructuring checklist

- Check the applicable folder annotations before splitting files.
- Review the resulting generated paths and reference targets.
- Remove definition-only opening lines and headings made redundant by autodef, including leftover blank lines.
- Keep meaningful headings, metadata, explicit roots, and needed compatibility aliases.
- Check references and annotation diagnostics after the move; other groves may refer to old absolute paths.

Implementation references: `src/mero/Parser.zig` and `src/mero/forest.zig` (`createDefs`, `setParentAmpNodes`, `fileStemName`, and `fileAutodefName`).
