# DONE Reject relative order annotations &=story

- [x] Reject signed orders without changing absolute or exclusive order.
  - `src/amp/parse.zig` returns `RelativeOrderUnsupported` before assigning order. Removed offset handling from `src/amp/Meta.zig` and `src/amp/Node.zig`.
  - Build and focused order tests passed. The full suite passed 24 of 25 tests with the existing `amp.parse` failure and leak for `&?proj`.
- [x] Verify diagnostics and update &syntax:metadata:order
  - In temporary Markdown and Zig files, `champ ch` reported each signed order once and ignored a code span. Under `&#10`, `champ pl -O 10` retained order 10 for rejected offsets and `&#20`, kept `&#0` and excluded `&^#30`.
- [x] Record the inconsistent results and open decisions in &relative_order
