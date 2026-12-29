# Find a release and its tasks

Use a fresh directory with a `project` subdirectory. Save the [minimal configuration](config.md#minimal-repository-scoped-configuration) as `config.zon` beside `project`. Replace the example `filepath` with the absolute path to `project`. Run the commands below from the directory containing `config.zon`.

The examples use `champ` on your PATH. To use a checkout, run `zig build` at its root and substitute the absolute path to `zig-out/bin/champ`.

## Write three files

In `project/&.md`, name the root and enable [file definitions](../amp/syntax/storage.md#generated-names).

```text
&&:project &.autodef:from_file
```

In `project/plan.md`, define a story named `:project:plan:release`.

```text
# WIP Prepare the &&release &=story
```

In `project/tasks.md`, link two tasks to the story.

```text
- [ ] Check the package. &release
- [x] Write the notes. &release
```

The [references](../amp/syntax/relationship.md) make the story an ancestor of both tasks across the file boundary. Each task keeps its own status.

## Find the work

```sh
champ --config config.zon ch
champ --config config.zon pl release
champ --config config.zon pl release '='
champ --config config.zon pl release '[x]'
```

| Command | Expected result |
| --- | --- |
| `ch` | The report includes `[Issues](count:0)`. Check that the selected grove points to `project`. |
| `pl release` | The open package check followed by the WIP story. Plan displays higher priority last by default. |
| `pl release '='` | Only the story has a WBS label. |
| `pl release '[x]'` | Only the completed notes task matches. |

If a result is missing, check the [query filters](query.md#metadata) and confirm that all three files are saved.

## Follow the link in Helix

Use the [Helix setup](lsp.md#helix-setup) with the same `config.zon`. Open `hx project/tasks.md` and wait for champ to index the grove.

1. Press `Space S` and type `release`. Workspace search includes the story and both tasks, including the completed one. Press `Esc` to close the picker.
2. Place the cursor on `&release` in the first task and press `gd`. Helix opens the story in `plan.md`. Press `Ctrl-o` to return.
3. Append ` &missing` to the first task and save. Press `Space d` to see the unresolved reference warning.
4. Close the picker, remove ` &missing` and save again. The warning clears. Run the same `ch` command to confirm zero issues.
