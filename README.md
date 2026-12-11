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

## Query AMP nodes

Use `champ plan` or `champ search` with the [query language](doc/query.md). For example, `champ search 'project:task' '#10'` finds matching paths with a declared order of at least 10. Quote filters that contain shell metacharacters.

Terminal output shows results from lowest to highest priority. Adjacent results from the same file share a heading, and a file can appear under multiple headings. Use `--reverse` to show the highest-priority results first.

Use `--edit` with either command to open matching files in Helix. Champ opens each file once, at its first result in query order. For example, `champ plan --edit --number 5 '#'` opens up to five distinct files with explicitly ordered nodes.

Use `-o FILE` or `--output FILE` with `plan` or `search` to save query results. Both `.md` and `.txt` use the compact Markdown format. A `.naft` file groups `Entry` nodes under `[File](name:...)`, with the source content, one-based line number, and effective date when available. Plan entries include the order, and search entries include the score with `--details`. For example, `champ plan -o plan.naft project`.

Use `--output DIR` with `export` to set the export output directory.

## Browse the AMP tree

Run `champ ch amp -o tree.html` to write a standalone HTML report with expandable branches and links to dependencies. Use `-o tree.md` for a linked Markdown outline and node sections. With Marksman active in Helix, use `gd` on a link and `Ctrl-o` to return.

Use `-o tree.naft` to save the usual check output to a file. Without `-o`, check output goes to the terminal. The long form is `--output FILE`.

## LSP workspace symbols

With `champ lsp` configured in Helix, press `Space S` to open the workspace symbol picker. Enter the same query parts separated by spaces. For example, `project #10` finds definitions whose path contains `project` and whose declared order is at least 10. Select a result and press Enter to jump to its declaration.

Champ indexes files on disk. Saving in the editor or running the LSP `reload` command refreshes the index. Champ also refreshes it periodically to pick up changes made outside the editor.

Use `Space d` to see Champ diagnostics for the current file and `Space D` for all indexed files. Ambiguous references also appear as informational diagnostics at their candidate definitions. Saving a fix updates the diagnostics after the next successful reload. For a terminal list ranked by status, effective order, and date, run `champ ch`. Use `champ ch -e -n 10` to open the ten highest-priority issue locations in Helix.

## Syntax

An AMP metadata item is essentially a _path_, a sequence of _parts_. This sequence starts with a `&` and ends at the first space, newline or end-of-file. In the future, support for parts with

## explain How to use IvyLee &doc &todo
