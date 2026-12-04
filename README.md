# Champ

Command-line Hero for the Ampersand Metadata Protocol (AMP)

This project contains a command-line utility to work with AMP data. It can:
- Search folders for AMP data
- Filter on specific paths
- Show unresolved AMP data

In the near future, we plan to:
- Support working with priorities, dates and durations

## Build and test

```sh
zig build
zig build test
zig build run -- --help
```

## List declared orders

Run `champ order` to list orders declared in the selected groves, from highest to lowest numeric value. Each result shows the filename, the one-based line number, and the original order tag, for example `tasks.md:12: &#+5`.

Use `champ order --open` to open the matching files together in Helix. Champ opens each file once, at its first declaration in the LSP sort order. Use `champ order -o -n 5` to open only the first five distinct files. `--order` is also accepted as a spelling of the command.

Use `--output DIR` to set the export output directory.

## LSP workspace symbols

With `champ lsp` configured as a language server in Helix, press `Space S` to open the workspace symbol picker. Select a result and press Enter to jump to its declaration.

Champ indexes files on disk. Saving in the editor or running the LSP `reload` command refreshes the index. Champ also refreshes it periodically to pick up changes made outside the editor.

Start the query with an order filter. Separate any additional AMP query terms with spaces.

| Query | Results |
| --- | --- |
| `#` | All nodes with an explicitly declared order |
| `#10` | Nodes with an explicitly declared order of 10 or higher |
| `#10 project` | The same order filter, narrowed by the AMP query term `project` |

Results use the declared order value and sort from lowest to highest. At the same order, undated entries come first, followed by dates from oldest to newest.

## Syntax

An AMP metadata item is essentially a _path_, a sequence of _parts_. This sequence starts with a `&` and ends at the first space, newline or end-of-file. In the future, support for parts with

## explain How to use IvyLee &doc &todo
