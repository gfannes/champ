# Champ CLI

Discover the installed interface with `champ --help`, or run the checkout with:

```sh
zig build run -- --help
```

Use a [scoped configuration](config.md) to avoid indexing unrelated groves. Query examples below use placeholder path component `project`; replace it with a name in the selected grove.

## Commands

| Command | Purpose |
| --- | --- |
| `pl`, `plan` | Find work; default statuses are Todo, Go, WIP, Question, Blocked |
| `se`, `search` | Query nodes, including statusless nodes unless explicitly filtered |
| `ch`, `check` | Annotation diagnostics; `amp`, `mero`, or `defs` selects a structure report |
| `lsp` | Language server over standard input/output |
| `ex`, `export` | Export; `--output DIR` selects the output directory |
| `wbs` | Work breakdown report |
| `perf` | Performance measurements |
| `test` | Application test command; not a replacement for `zig build test` |

The command parser accepts options before or after a command. Query parts for plan/search follow the command and use the shared [query language](query.md). Quote shell metacharacters.

```sh
champ --config FILE pl 'project'
champ --config FILE pl '='
champ --config FILE se 'project:task' '#10'
champ --config FILE pl '.' '~' '2099-12-31'
```

The second command finds labelled WBS work, not every task bullet. The fourth explicitly includes all statuses and statusless nodes through a future cutoff, but still applies worker filtering; it is not an unconditional inventory.

## Selection and presentation

- `--config FILE` / `-u`: choose the main configuration.
- `--grove NAME` / `-g`: override selected groves; repeat to select several.
- `--max-order VALUE` / `-O`: cap effective order for plan; search currently collects without this cap.
- `--reverse` / `-r`: display plan/search results highest first. This also changes [which locations open](#edit-matching-locations).
- `--details` / `-d`: additional details where supported; repeat for more detail in supporting commands.
- `--verbose LEVEL` / `-v` and `--log FILE` / `-l`: logging controls.
- `--scan` / `-s` and `--parse` / `-P`: diagnostic scan/parse switches; consult help and source before relying on them for normal discovery.

`--all` is accepted, but plan currently does not use it to remove implicit filters. Use explicit selectors instead of assuming it means every node.

Results carry source text and file headings. Adjacent entries from the same file share a heading; a file may reappear later. [Ranking and display direction](query.md#result-order) are distinct.

## Edit matching locations

Use `--edit` / `-e` with check, plan, or search. For plan/search, champ visits matches in the opposite order from the display and opens each file once in Helix. By default this selects the highest-ranked match in each file. With `--reverse`, it selects the lowest-ranked match instead. The same traversal determines which files reach the `--number COUNT` / `-n` limit. This limit does not truncate printed query results.

To open up to five files at their highest-ranked matches with order metadata, omit `--reverse`. The second command opens up to ten diagnostic locations, which can include multiple issues in one file.

```sh
champ --config FILE pl --edit --number 5 '#'
champ --config FILE ch --edit --number 10
```

Check opens ranked diagnostic locations; do not invoke edit options in an unattended agent session unless opening the editor is intended.

## Reports

| Command | Output |
| --- | --- |
| Plan/search `-o results.md` or `.txt` | Compact Markdown-style text without terminal color |
| Plan/search `-o results.naft` | Structured file groups and entries |
| Check `-o issues.naft` | Usual check report saved to a file |
| Check `-o tree.md` | Linked AMP tree outline and node sections |
| Check `-o tree.html` | Standalone expandable AMP tree report |

For check, the `.md` and `.html` extensions select the AMP tree report even without the `amp` argument. Use `ch -o issues.naft` for diagnostics.

NAFT query reports group `Entry` nodes under `[File](name:...)`, with source text, one-based line number, and effective date when available. Plan entries include effective order; search entries include score with `--details`. Plan/search do not support HTML reports. Check does not accept `.txt` as its report extension.

```sh
champ --config FILE pl -o results.naft 'project'
champ --config FILE ch amp -o tree.html
```

In Helix with Markdown navigation support, use `gd` on a report link and `Ctrl-o` to return.

## Annotation checks

Run `champ --config FILE ch` after editing AMP. Check selected groves and file locations before attributing issues to the change. Diagnostics include loading/configuration issues, unresolved and ambiguous references, and invalid annotations. For automated checks, verify that a report was produced and inspect its `[Issues]` count. Champ can print a configuration parse error and help to standard error and still exit successfully.

Folder diagnostic controls are documented under [LSP diagnostics](lsp.md#diagnostics-and-reloads) and apply to CLI checks too. Never suppress existing issues merely to make validation output look clean.

Implementation references: `src/cfg/cli.zig`, `src/app.zig`, and `src/app/{plan,search,check,file_groups}.zig`.
