# TODO Complete the sandboxed end-to-end test system &=story

Outcome: one NAFT file describes a complete test folder, and the runner reliably detects behavioral regressions in champ.

- Agreed: extend the existing `ee/` fixtures and `rakefile.rb`; keep each case self-contained in one NAFT file.
- Existing runner unpacks fixtures with `naft -u`, generates a local grove configuration, and invokes champ. It selects only the last fixture and has no output assertions.
- This story records planned work; implementation requires agreement on the blocking decisions and approval.

## TODO Define the test contract

- [?] How should a case declare commands and expectations?
  - Choose NAFT metadata versus test-control files inside the unpacked folder; account for the existing unpacker.
  - Cover argument boundaries, working directory, grove configuration, exit status, stdout, stderr, and generated reports without interpreting arbitrary shell text.
- [?] How should output be compared reproducibly?
  - Choose exact snapshots, structured assertions, or a combination.
  - Define treatment of sandbox paths, terminal color, dates, and ordering; do not normalize away behavior under test.
  - Decide how date-sensitive cases obtain a stable reference date and how expected results are reviewed/updated.
- [?] Which coverage is required for the first complete suite?
  - Map existing fixtures and documented examples to an agreed minimum; distinguish later expansion from completion criteria.
  - Decide whether protocol-level LSP tests belong here or in a separate suite; interactive editor checks remain separate.
- [?] How should the runner select its tools?
  - Choose a locally built champ executable and the supported NAFT unpacker prerequisite.
  - Avoid requiring global installation or modifying user configuration; document tool/version requirements.

## TODO Complete the runner

- [ ] Implement the agreed case contract and assertions.
- [ ] Discover all cases and support focused selection.
  - Replace the hard-coded list and final-case slice; make execution order deterministic and fail clearly for invalid or empty selections.
- [ ] Isolate each sandbox and invocation.
  - Keep generated files/configuration within the sandbox; prevent fixture paths escaping it or overwriting runner control files.
  - Do not select personal groves or depend on user configuration. Bound process execution and report timeouts.
- [ ] Report actionable failures and suite status.
  - Show case, command, exit mismatch, and output differences; return nonzero when any case fails.
  - Clean successful sandboxes and retain enough failed-case evidence to reproduce failures without leaking state between runs.
- [ ] Convert existing fixtures into asserted cases.

## TODO Cover documented behavior

- [ ] Add agreed AMP storage and syntax cases.
  - Autodef, aliases, reference direction/resolution, opening paragraphs, file/folder scope, Markdown and source comments.
- [ ] Add agreed metadata and query cases.
  - Workers, statuses, WBS, dates, order, cost aggregation, implicit filters, ranking, and display direction.
- [ ] Add agreed configuration and report cases.
  - Grove selection/defaults/limits, diagnostics, report formats, and source locations.
- [ ] Document suite usage and coverage gaps.
  - Include running all/selected cases, adding a self-contained fixture, reviewing expectations, and reproducing a failure.

Acceptance:
- One command runs every agreed case without global installation or personal grove/configuration changes; a focused command runs a selected case.
- Each case's single NAFT file supplies its sandbox and test specification; no case depends on another case's outputs.
- Deliberate exit-status, output, or report regressions fail the suite with a useful difference; a successful process exit alone cannot make incorrect output pass.
- Repeated runs produce the same result under the documented environment, and sandbox writes stay confined.
- Existing fixtures and the agreed documentation coverage have assertions; deferred coverage and untested LSP/editor behavior are explicit.
