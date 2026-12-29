# Champ language server

Run `champ lsp` as a language server over standard input and output. Champ indexes groves selected in its [configuration](config.md). To select a grove explicitly, use a command such as `champ -g project lsp` in the editor's language-server configuration.

## Helix setup

For the [release walkthrough](start.md), replace the two absolute paths below with the built executable and the walkthrough's `config.zon`. Merge these entries into Helix's `languages.toml` (normally `~/.config/helix/languages.toml` on Linux). If Markdown already has an entry, add `"champ"` to its language server list and preserve any other servers.

```toml
[language-server.champ]
command = "/absolute/path/to/champ/zig-out/bin/champ"
args = ["--config", "/absolute/path/to/config.zon", "lsp"]

[[language]]
name = "markdown"
language-servers = ["champ"]
```

Start a new Helix session. If Helix asks about workspace trust, review the workspace before enabling language servers. Champ reads saved files. If search is empty, run the same executable with the same `--config` path and replace `lsp` with `ch` to verify the grove and diagnostics.

## Search and complete

| Helix operation | LSP request | Champ behavior |
| --- | --- | --- |
| `Space S` | `workspace/symbol` | Searches indexed AMP nodes using the [query language](query.md). Select a result to jump to its indexed source location. |
| `Space s` | `textDocument/documentSymbol` | Lists AMP locations in the current file, including definitions and references with a source position. Entries for Done nodes are omitted. |
| Type `&` | `textDocument/completion` | Suggests names of indexed AMP nodes that have no children. |

Editor commands follow [Helix's default keymap](https://docs.helix-editor.com/keymap.html#space-mode).

### Workspace query examples

Type a query into `Space S`, separating parts with spaces:

| Query | Matches |
| --- | --- |
| `project #10` | A path containing `project` and an explicitly declared order of at least 10. |
| `~ yamaha` | Statusless nodes whose path contains `yamaha`. |
| `~ymaha` | A fuzzy path match across statuses, including statusless nodes. |
| `[ ] @alex $1d5h` | Todo nodes assigned directly or through ancestors to `alex`, with direct cost of at least 13 hours. |

Without a status selector, the picker includes nodes with and without a status. Use `.` for any present status, a standalone `~` for statusless nodes, or `\` for Todo. Worker/date filters and ranking follow the [query rules](query.md#result-order). The result bound `lsp.max_array_size` defaults to 100.

File-level matches can jump to the beginning of a file. For a folder match, Champ first tries the folder's `&.md`, then another file location recorded for that node. If neither exists, it creates a temporary Markdown page with the original folder path. These pages are removed when the server exits. Helix's Path column reflects the destination it will actually open.

## Navigate

| Helix operation | LSP request | Champ behavior |
| --- | --- | --- |
| `gd` | `textDocument/definition` | Jumps from an indexed AMP location under the cursor to its recorded definition. |
| `gr` | `textDocument/references` | Lists references to the AMP node under the cursor; ambiguous references combine locations from tied candidates without duplicates. |
| `goto_declaration` | `textDocument/declaration` | Lists plan results in the current file. |
| `gi` | `textDocument/implementation` | Lists plan results across selected groves. |
| `gy` | `textDocument/typeDefinition` | Lists the highest-priority entry from each contiguous file group in the plan; a file can appear in separate groups. |

Navigation keys follow [Helix's default Goto keymap](https://docs.helix-editor.com/keymap.html#goto-mode).

At line 1, column 1, `gr` can use the file-level definition, including a filename-derived one. File-level results open at line 1, column 1. Folder-level results jump to their own entry in a shared temporary Markdown report linking original folders; it is removed on exit. An AMP path under the cursor takes precedence. For ordinary lookups, a reference token takes precedence over an overlapping enclosing node.

Ambiguous references still use the first tied candidate for dependency aggregation, even though `gr` displays references for all of them. Reference results show definitions first when requested. Within definitions and within references, ranking is highest-priority-first; each reference is ranked by its enclosing node, and equal ranks retain index order.

Declaration, implementation, and type-definition shortcuts read query parts from `.extra` in `~/.config/champ/fui.zon` on each request. When absent, they use the default plan query. See [file-UI configuration](config.md#file-ui-configuration) for an example.

## Diagnostics and reloads

Use `Space d` for current-file diagnostics and `Space D` for all indexed files. Use `[d` and `]d` to move between diagnostics in the file.

Champ publishes recoverable loading issues, including unresolved references, ambiguities, invalid annotations and configuration, missing parent definitions, and unsupported extensions. An ambiguous reference is a warning at the reference. Candidate definitions in other files also receive informational diagnostics.

Add `&.error:ambiguous:mute` or `&.error:unresolved:mute` to a folder's `&.md` to suppress the corresponding reference issues in its subtree. `&.error:other:mute` suppresses wikilink issues and other diagnostics, such as invalid annotations or unsupported extensions, throughout that scope. Settings can be combined. Muting ambiguity also suppresses informational diagnostics on its candidates. These settings apply to `champ ch` too.

Saving a known file normally reparses that file and rebuilds AMP dependencies and diagnostics across groves. Requests wait during this in-place update. Replaced file data stays allocated until the next full reload.

Watched-file notifications, the `reload` code action (`Space a`), and saves that cannot be handled in place trigger a full reload. Champ checks configuration changes about once a second and performs a full refresh every five minutes. Requests can use the previous successful snapshot while a full reload builds. The index becomes available after the first successful load.

After a successful reload, Champ publishes current diagnostics and clears fixed issues. Helix controls picker ordering. Use `champ ch` for the list ranked by status, effective order, and date, or `champ ch -e -n 10` to open the ten highest-priority issue locations.

Implementation reference: `src/app/lsp.zig`.
