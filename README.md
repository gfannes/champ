# Champ

Command-line Hero for the Ampersand Metadata Protocol (AMP)

This project contains a command-line utility to work with AMP data. It can:
- Search folders for AMP data
- Filter on specific paths
- Show unresolved AMP data

In the near future, we plan to:
- Support working with priorities, dates and durations
- Support LSP

## Build and test

```sh
zig build
zig build test
zig build run -- --help
```

## Syntax

An AMP metadata item is essentially a _path_, a sequence of _parts_. This sequence starts with a `&` and ends at the first space, newline or end-of-file. In the future, support for parts with

## explain How to use IvyLee &doc &todo
