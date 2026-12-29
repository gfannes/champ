# Champ

Command-line Hero for the Ampersand Metadata Protocol (AMP).

This repository contains AMP and champ, its CLI/LSP implementation. AMP stores names, relationships, and metadata in files and folders. Champ indexes configured groves, queries work, reports annotation issues, and supports editor navigation.

## Documentation

[Find a release and its tasks](doc/champ/start.md) walks through a small AMP workspace, CLI queries and Helix navigation.

- AMP: [syntax and interpretation](doc/amp/syntax/&.md), [definitions](doc/amp/syntax/definition.md), [storage and scope](doc/amp/syntax/storage.md), [relationships](doc/amp/syntax/relationship.md), and [metadata](doc/amp/syntax/metadata.md).
- Champ: [configuration](doc/champ/config.md), [CLI and reports](doc/champ/cli.md), [queries and ranking](doc/champ/query.md), and [LSP/Helix](doc/champ/lsp.md).
- Processes: [daily initialization](doc/process/init.md) and [agent startup and handoff](doc/process/agent.md).
- Agents: start with [AGENTS.md](AGENTS.md) and the selected work item. The [onboarding roadmap](wbs/epic/ai/onboard.md) distinguishes completed guidance from remaining documentation and pilot work.

`doc/` describes available functionality, fixed specifications, and documented processes. `wbs/` contains structured development work; `misc/` contains loose proposals and historical/exploratory notes, not authoritative reference.

## Build and test

```sh
zig build
zig build test
zig build run -- --help
```

Run relevant tests with a name filter, for example:

```sh
zig build test '-Dtest-filter=AMP cost'
```

For annotation checks and CLI examples, first select a [repository-scoped configuration](doc/champ/config.md) so validation does not unintentionally include unrelated workspaces.
