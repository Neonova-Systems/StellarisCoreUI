# DECISION.md

**Feature:** Type-safe, test-driven Lisp port of the AGS shell, replacing the TypeScript config.

**Acceptance criteria:**
1. `make -C lisp test` exits 0 and prints the assertion count.
2. `make -C lisp check` compiles every `lisp/*.lisp` with warnings escalated to errors and exits 0.
3. Every pure function in `lisp/state.lisp` has a characterization test with an independent, known literal expected value.
4. `check-type` guards the JSON reader/writer, shell-command results, and signal callback arguments.
5. One SBCL process hosts every window (dashboard, corners, OSDs, menus) and serves the `ags request` command table.
6. Every `.ts`/`.tsx` file has a Lisp equivalent. Deleting the TSX tree is a separate, explicitly approved step.

**Stop condition:** criteria 1-6, with the command and its output in the report.

**Scope boundary:** No new UI features. No change to the kit's public macros beyond what the port needs. TSX stays until parity.

**Reuse:**
- Assertion framework: `domain-specific-language-lisp/tests/framework.lisp` (copy, rename package to `ags-tests`)
- Compile gate: `domain-specific-language-lisp/tests/check.sh` and `check-file.lisp`
- Typed macros: `define-checked-type` and `strictness-declaim-form` in `dsl-kit.lisp`, plus the Common Lisp `check-type` its macros emit
- State and JSON: `lisp/state.lisp`
