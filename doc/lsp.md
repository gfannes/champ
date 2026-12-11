# Champ language server

Run `champ lsp` as a language server over standard input and output. Champ indexes the groves selected in its configuration. To select a grove explicitly, use a command such as `champ -g gat lsp` in your editor’s language-server configuration.

## Search and complete

| Helix operation | LSP request | Champ behavior |
| --- | --- | --- |
| `Space S` | `workspace/symbol` | Searches indexed AMP nodes using the [query language](query.md). Select a result to jump to its indexed source location. |
| `Space s` | `textDocument/documentSymbol` | Lists AMP locations in the current file, including definitions and references with a source position. Entries for Done nodes are omitted. |
| Type `&` | `textDocument/completion` | Suggests the names of indexed AMP nodes that have no children. |

The editor commands above use [Helix’s default keymap](https://docs.helix-editor.com/keymap.html#space-mode).

### Workspace query examples

Type the query directly into `Space S`, separating parts with spaces.

| Query | Matches |
| --- | --- |
| `project #10` | A path containing the component `project` and an explicitly declared order of at least 10. |
| `~ yamaha` | Statusless nodes whose path contains the component `yamaha`. |
| `~ymaha` | A fuzzy path match across all statuses, including statusless nodes. |
| `[ ] @lander $1d5h` | Todo nodes assigned directly to Lander with a cost of at least 13 hours. |

Without an explicit status selector, the picker includes nodes with and without a status. Use `.` for any present status, a standalone `~` for statusless nodes, or `\` for Todo. Dates and ranking follow the [query rules](query.md#result-order). The server returns at most `lsp.max_array_size` results, which defaults to 100.

File-level matches can jump to the beginning of a file. For a folder match, Champ first tries the folder’s `&.md`, then another file location recorded for that node. If neither exists, Champ creates a temporary Markdown page with the original folder path. Champ removes these pages when the server exits. Helix’s **Path** column reflects the destination it will actually open.

## Navigate

| Helix operation | LSP request | Champ behavior |
| --- | --- | --- |
| `gd` | `textDocument/definition` | Jumps from an indexed AMP location under the cursor to its recorded definition. |
| `gr` | `textDocument/references` | Lists references to the AMP node under the cursor. On an ambiguous reference, it combines the locations for all tied candidates and removes duplicates. |
| `goto_declaration` | `textDocument/declaration` | Lists plan results in the current file. |
| `gi` | `textDocument/implementation` | Lists plan results across the selected groves. |
| `gy` | `textDocument/typeDefinition` | Lists the highest-priority entry from each contiguous file group in the plan. A file can appear more than once if its entries occur in separate groups. |

The navigation keys above follow [Helix’s default Goto keymap](https://docs.helix-editor.com/keymap.html#goto-mode).

At line 1, column 1, `gr` can use the file-level AMP definition, including a definition derived from the filename. File-level results open at line 1, column 1. Folder-level results each jump to their own entry in a shared temporary Markdown report with links to the original folders. Champ removes the report when the server exits. An AMP path under the cursor takes precedence. For ordinary lookups, a reference token takes precedence over an overlapping enclosing node. Ambiguous references still use the first tied candidate for dependency aggregation, even though `gr` displays references for all of them.

Go to References shows definitions first when requested. Within definitions and within references, Champ uses the [Plan ranking](query.md#result-order), with the highest priority first. Each reference is ranked by its enclosing AMP node. Equal ranks keep their index order.

Declaration, implementation, and type definition are plan shortcuts. They read query parts from the `.extra` array in `~/.config/champ/fui.zon` on each request. When that setting is absent, they run the default plan query. For example, the following limits all three shortcuts to Todo and WIP nodes under the `project` path component.

```zon
.{
    .extra = .{ "\\/", "project" },
}
```

## Diagnostics and reloads

Use `Space d` to see diagnostics associated with the current file and `Space D` to see diagnostics for all indexed files. Use `[d` and `]d` to move between diagnostics in the current file. [Helix diagnostics keys](https://docs.helix-editor.com/keymap.html#space-mode)

Champ publishes recoverable loading issues, including unresolved references, ambiguities, invalid annotations and configuration, missing parent definitions, and unsupported extensions. An ambiguous reference is a warning at the reference itself. Candidate definitions in other files also receive informational diagnostics so the ambiguity appears in their file pickers.

Add `&.error:ambiguous:mute` or `&.error:unresolved:mute` to a folder’s `&.md` to suppress the corresponding issues for references in that folder and its subfolders. Add `&.error:other:mute` to suppress wikilink issues and other diagnostics, such as invalid annotations or unsupported extensions, throughout the same folder scope. The settings can be combined. Muting an ambiguity also suppresses the informational diagnostics on its candidate definitions. The same settings apply to `champ ch`.

Champ builds its index from saved files. Saving a known file normally reparses that file and rebuilds AMP dependencies and diagnostics across all groves. Requests wait during this in-place update. Replaced file data stays allocated until the next full reload.

Watched-file notifications, the `reload` code action (`Space a` in Helix), and saves that cannot be handled in place trigger a full reload. Champ checks for configuration changes about once a second and performs a full refresh every five minutes. Requests can use the previous successful snapshot while a full reload builds. The index becomes available after the first successful load.

After a successful reload, Champ publishes the current diagnostics and clears issues that have been fixed. Helix controls diagnostic picker ordering. Use `champ ch` for the list ranked by status, effective order, and date, or `champ ch -e -n 10` to open the ten highest-priority issue locations in Helix.
