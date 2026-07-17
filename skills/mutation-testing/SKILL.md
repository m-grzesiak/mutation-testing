---
name: mutation-testing
description: "Mutation-test one Java class against its test with pitest to surface the behavior a green suite leaves untested or unasserted. Use when the user wants to find test gaps, check test strength/quality, or run mutation testing on a class. Report-only, one class per run."
argument-hint: "<ClassName> <TestName> [options]"
---

Run pitest mutation testing for a given class + test. The deliverable is the **survivors** and their interpretation —
the behavior left untested or unasserted — not the headline score.

Requires Bash, a JDK matching the project, and Maven (the project `./mvnw` wrapper or a system `mvn`).

## Steps

1. **Resolve class and test to fully-qualified names.** Accept a file path (optionally `@`-prefixed), a simple name, or
   an FQN for each; from a path or `grep -rl` hit, read the file's `package` to build the FQN. If the user named only
   the class, find its test by convention (`<ClassName>Spec`, then `<ClassName>Test`) under the test sources. **A test
   you inferred rather than the user named must be confirmed** — use `AskUserQuestion` for a Yes/No ("Use `<TestFQN>` as
   the test?") and proceed only on Yes; on No, or if none/several match, use whatever test the user gives. Done when the
   class and test FQNs both resolve to files that exist.

2. **Run the script** — `scripts/run.sh` inside this skill's own directory (the harness reports its absolute base path
   when the skill is invoked; the script works wherever the skill is installed). Call it from anywhere inside the target
   repo:
   ```
   <skill-dir>/scripts/run.sh <CLASS_FQN> <TEST_FQN>
   ```
   First run is slower while pitest downloads. Done when pitest prints its `Generated N mutations Killed M` summary and
   the report path.

   **Optional hints.** Map extra hints (arg string or plain language) onto the script's env vars, set inline (don't
   invent flags — the script takes only the two positional args): "stronger/aggressive" → `PITEST_MUTATORS=STRONGER`,
   "everything/ALL" → `PITEST_MUTATORS=ALL`; a named module ("run it on `core`") → `PITEST_MODULE_DIR=<dir>`; a named
   or corrected test framework ("it's JUnit 4") → `PITEST_TEST_PLUGIN=junit4` (or `junit5`/`junit6`). Full override list
   in [`references/reference.md`](references/reference.md). No hints → two positional args only (applies `DEFAULTS`).

3. **Read the survivors the script surfaced, and sort them into two buckets.** The script prints a `>> SURVIVORS (N) …`
   section — one raw pitest `<mutation>` line per survivor, each carrying `status`, `<lineNumber>`, `<mutatedMethod>`,
   `<mutator>` and a human-readable `<description>` inline (the full report is at the `mutations.xml` path the script
   printed, same fields — go there only if you need more than the printed lines). If the script prints
   `>> SURVIVORS: none`, every covered mutant was killed — say so with the score and stop; there is nothing to close.

   The two statuses mean very different things — keep them apart from here on:
    - **`NO_COVERAGE`** — no test ever executes that line (the method is never called). The gap is a **missing test**.
    - **`SURVIVED`** — a test runs the line but nothing asserts the behavior the mutation changed. The gap is a **weak
      assertion**.

   Read the mutated line for each survivor so you can talk about behavior. Mark as not-worth-killing (don't dwell on
   them) the obvious ones: getters, `toString`/`equals`/`hashCode`, log lines, or any mutant whose only possible kill is
   asserting an implementation detail or duplicating the mutated line in the assertion — that's an equivalent mutant,
   and chasing it means a brittle test. Done when every survivor is sorted into `NO_COVERAGE` or `SURVIVED` and marked
   worth-killing or not.

4. **Write the report for a human — lead with the finding, not the raw data.** This skill is **report-only**: never
   write or edit the test file or production code. Structure the report so the reader immediately learns what's wrong
   and what to do, in this order:

    1. **One-line verdict**: the score plus a plain-language sentence — e.g. "your tests only call `clamp` and `grade`;
       the other 8 methods have no test at all". **No pitest jargon in the body** — no mutator class names (
       `ConditionalsBoundaryMutator`), no "mutant". Talk about methods and behavior.
    2. **Group by production method, split by the two buckets from step 3:**
        - **missing test** — name the methods and how many mutations each has; the action is "these are never exercised
          — call them".
        - **weak assertion** — per method, state in plain behavioral terms what a test would need to pin down (e.g.
          "assert `clamp` returns exactly `lo` and `hi` at the boundaries") — the behavior left unasserted, not how to
          reproduce the mutated line.
    3. **Close with a single pointer to the report file** (e.g. "full per-mutant data:
       `target/pitest/report/mutations.xml`") — keep the raw `<mutation>` dump, per-mutant tables, and `<details>`
       appendices out of the report. If you quote a mutation inline, quote pitest's own `<description>`; anything you
       add about how a mutator works is your own knowledge, not the report's.

   One rule that always holds: **never silently drop survivors — whenever you collapse many into a count, state the
   count** (e.g. "`applyDiscount` — 16 mutations, no coverage") so nothing looks covered that isn't (the per-method
   counts in the body carry this — that's why the raw dump isn't needed).

## Troubleshooting

On any script error (`could not find source`, Gradle detected, no test framework, module/Maven/JDK issues), the
full table — symptom → fix, plus env overrides and compatibility — is in
[`references/reference.md`](references/reference.md).
