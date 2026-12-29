# Start or resume AMP work

## Start in the working repository

Launch the CLI from the repository that owns the work. For a fresh-session check, start a new session without restoring a conversation. Replace the placeholders in this request.

```text
Read this workspace's AGENTS.md and <work item>, including its parent
context, open questions, work breakdown and acceptance criteria.
Use /home/geertf/decode-it/champ/AGENTS.md to find the relevant shared
AMP and champ references. Follow local conventions for this workspace.
Report any files you could not read.

This session is read-only. Summarize what is complete, what remains,
unresolved decisions and the next action requiring approval.
```

For approved work, replace the last paragraph with the specific task, permitted edits and checks. For example, "Update only the examples in <file> and the corresponding task in <work item>. Check links and run a scoped annotation scan. Leave implementation files unchanged."

When working in champ, the local and shared entry points are the same file. Elsewhere, use champ's [AMP index](../amp/syntax/&.md) and [tool references](../../README.md#documentation) as shared guidance. Champ's folder layout and local editing rules apply only in champ.

## Check which instructions apply

- **Codex CLI** builds its instruction list at startup. It checks Codex home (normally `~/.codex`), then directories from the project root through the launch directory. At each level, `AGENTS.override.md` takes precedence over `AGENTS.md`. Project fallback names can also be configured. Closer instructions take precedence. The default combined project limit is 32 KiB. Start a fresh session after changing the instruction files. See [Codex instruction discovery](https://learn.chatgpt.com/docs/agent-configuration/agents-md).
- **Rovo Dev CLI** uses `~/.rovodev/AGENTS.md` for user memory and `AGENTS.md` or `AGENTS.local.md` for project memory. Atlassian lists user memory first, then the current directory, then parents from nearest to farthest. Its [memory guide](https://support.atlassian.com/rovo/docs/use-memory-in-rovo-dev-cli/) does not specify the tie-break between the two project filenames. Ask for an explicit read. The `/memory` command edits memory.

## Check shared read access

1. Ask the agent to read the shared entry point and identify the linked reference it used. Finding a link does not establish access to its target.
2. If a read fails, record the path and error. Check operating-system access and the session's tool permissions separately. Request only the missing reads. Leave dependent work pending until the relevant guidance is available.
3. After an access change, retry the same read in the intended workspace. If access remains blocked, provide the relevant text in the session and record which originals could not be verified.

**Codex CLI.** If the session already permits reads, no extra root is needed. With [permission profiles](https://learn.chatgpt.com/docs/permissions), the person managing the active profile can add exact paths to its filesystem table. For example, in a profile named `work`, merge the needed entries below, adding other linked files only as required.

```toml
[permissions.work.filesystem]
"/home/geertf/decode-it/champ/AGENTS.md" = "read"
"/home/geertf/decode-it/champ/README.md" = "read"
"/home/geertf/decode-it/champ/doc" = "read"
```

Use the selected profile at launch and verify the reads in a new session. Defining a table alone does not select a profile. Legacy `sandbox_mode` or `--sandbox` takes precedence over profile settings. Avoid [`--add-dir`](https://developers.openai.com/codex/cli/reference) for this purpose because it grants write access.

**Rovo Dev CLI.** Start `acli rovodev run` in the working repository. If prompted, review the requested file read. The [CLI settings](https://support.atlassian.com/rovo/docs/manage-rovo-dev-cli-settings/) control tools such as `open_files`. Allowing a tool does not establish that it can read a sibling checkout. The reviewed documentation gives no verified launch option for a read-only sibling directory. Use the blocked-read procedure above if needed.

## Validate and hand off approved work

- Preserve identifiers and references. Check open decisions before acting. A recorded plan or proposal alone grants no permission to edit.
- For champ documentation, review the diff, run `git diff --check`, check links and run `champ --config FILE ch` with a [repository-scoped configuration](../champ/config.md#minimal-repository-scoped-configuration). Compare issues with a baseline from the same grove. Documentation alone usually needs no build.
- For champ implementation changes, use the [build and test commands](../../README.md#build-and-test). Select tests for the changed behavior and report failures or skipped checks.
- Update the existing nested work item. Keep remaining tasks, questions and blockers visible. Mark work done only against its acceptance criteria. Put decisions, changed files, evidence, limitations and approval boundaries under the relevant task as unmarked bullets.
- Condense completed work into its useful outcome and rationale. Keep unfinished work in place and obtain approval before moving material. A fresh agent should be able to resume from the work item alone.
