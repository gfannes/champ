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

Use `--open` with either command to open matching files in Helix. Champ opens each file once, at its first result in query order. For example, `champ plan --open --number 5 '#'` opens up to five distinct files with explicitly ordered nodes.

Use `--output DIR` to set the export output directory.

## LSP workspace symbols

With `champ lsp` configured in Helix, press `Space S` to open the workspace symbol picker. Enter the same query parts separated by spaces. For example, `project #10` finds definitions whose path contains `project` and whose declared order is at least 10. Select a result and press Enter to jump to its declaration.

Champ indexes files on disk. Saving in the editor or running the LSP `reload` command refreshes the index. Champ also refreshes it periodically to pick up changes made outside the editor.

## Syntax

An AMP metadata item is essentially a _path_, a sequence of _parts_. This sequence starts with a `&` and ends at the first space, newline or end-of-file. In the future, support for parts with

## explain How to use IvyLee &doc &todo
