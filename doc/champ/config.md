# Champ configuration

Champ indexes named filesystem roots called groves. The default main configuration is `~/.config/champ/config.zon`. Use `--config FILE` (short form `-u`) to select another ZON file; a relative config filename is resolved from the current working directory.

## Minimal repository-scoped configuration

Create a configuration file in the workspace with an absolute grove path appropriate for the machine:

```zon
.{
    .groves = .{
        .{
            .name = "project",
            .filepath = "/absolute/path/to/project",
            .include = .{"md", "zig"},
        },
    },
    .selected_groves = .{"project"},
}
```

Then use `champ --config FILE ch` or `champ --config FILE pl`. The file is parsed as ZON data, so use aggregate literals such as `.{ "md", "zig" }` without Zig address-of expressions.

Do not change global grove configuration merely to validate one repository. Grove selection does not grant filesystem access; agent permissions and operating-system access are separate.

## Fields and defaults

| Field | Default / behavior |
| --- | --- |
| `groves` | Empty list; define at least one usable grove |
| `selected_groves` | Supply a nonempty list of grove names here or select groves with `--grove` |
| `default_worker` | Absent; queries without worker selectors then retain only unassigned nodes |
| `lsp.max_array_size` | 100 results for bounded LSP arrays |
| Grove `name` | Required name used by selection |
| Grove `filepath` | Required folder path; use an absolute path for portable invocation |
| Grove `include` | Absent means no extension filter; unsupported extensions can still produce diagnostics |
| Grove `max_size` | Absent means no per-file size limit; when present, file size must be strictly smaller, in bytes |
| Grove `max_count` | Absent means no file-count cap; supported candidate files count before the size check |

Extensions in `include` can be written as `"md"` or `".md"`; the loader normalizes the leading dot. The parser must also support the selected file language. Including Markdown is necessary for folder `&.md` files to be loaded; they do not bypass the extension filter.

Repeat `--grove NAME` / `-g NAME` to override `selected_groves` for that invocation. Each name selects a configured grove, independently of any AMP path in the query.

Without a command-line selection, omitting `selected_groves` causes `ExpectedConfigDefault` when loading the forest. An empty list causes `ExpectedAtLeastOneGrove`. Unknown names can silently select nothing. If results are unexpectedly empty, run `champ --config FILE ch` and check the reported grove names and paths.

## Stored folder rules versus tool configuration

[AMP storage rules](../amp/syntax/storage.md) define filesystem-to-node mapping, autodef, opening paragraphs, and scope. Enable generated names through the documented `&.autodef:...` annotations in folder `&.md` files.

Current limitations:

- The main grove schema declares `autodef`, but the forest loader does not use it to enable folder/file autodef. Use the AMP folder directives instead.
- `max_memsize` is parsed, but the memory-limiting allocation path is disabled. Do not rely on it as an enforced memory bound.
- Historical `&.include`, `&.max_size`, and `&.max_count` proposals are not accepted folder directives by the current implementation; use grove configuration fields.

## File-UI configuration

LSP declaration, implementation, and type-definition plan shortcuts read `~/.config/champ/fui.zon`, not `fui.zig`. Its `.extra` array supplies query parts:

```zon
.{
    .extra = .{"\\/", "project"},
}
```

This selects Todo or WIP under `project`, subject to normal worker/date filters. These shortcuts read the file on each request. When `.extra` is absent, they use the default plan query. The schema also declares `worker`; do not assume it overrides the query worker filter, since the current shortcut path uses the main `default_worker`.

See [LSP](lsp.md) for indexing refresh behavior and [queries](query.md) for implicit filters.

Implementation references: `src/cfg/cli.zig`, `src/cfg/file.zig`, `src/mero/forest.zig` (`loadGrove`), and `src/app/lsp.zig`.
