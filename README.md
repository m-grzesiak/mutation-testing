# mutation-testing

[![skills.sh](https://skills.sh/b/m-grzesiak/mutation-testing)](https://skills.sh/m-grzesiak/mutation-testing)

A Claude Code / Agent Skill that runs [pitest](https://pitest.org) mutation testing on **one Java
class and its test**, then reports the gaps a green test suite still misses — surviving mutants,
interpreted as plain-language behavior your tests don't actually assert.

Report-only: it never edits your tests or your build. Scope is one class per run.

## Why

A passing test suite tells you the code runs. It doesn't tell you whether the tests would catch a
regression. Mutation testing answers that by deliberately breaking the production code (e.g.
flipping a `<` to `<=`, deleting a call) and checking whether any test fails. A mutant that
survives means some behavior change goes undetected.

This skill runs that process for a single class + test pair and turns the raw pitest output into
two buckets a human can act on:

- **Not tested at all** (`NO_COVERAGE`) — the method is never even executed by the test.
- **Tested but under-asserted** (`SURVIVED`) — the test runs the line, but nothing checks the
  behavior a mutation changed.

## Install

Via [skills.sh](https://skills.sh):

```bash
npx skills add m-grzesiak/mutation-testing
```

Or point it at any Claude Code / Agent Skills-compatible harness that supports the `SKILL.md`
format.

## Requirements

- Bash
- A JDK matching your project
- Maven (your project's `./mvnw` wrapper, or a system `mvn`)

Supports Maven projects on JUnit 4, JUnit 5, JUnit 6, and Spock 2. Gradle is not supported.

## Usage

The agent fires the skill on its own when you ask to check test strength, find test gaps, or run
mutation testing on a class — or you can invoke it explicitly with a class and its test (simple
names, FQNs, or file paths):

```
/mutation-testing Money MoneyTest
```

It then reports the survivors as a plain-language, per-method breakdown of the behavior your tests
don't actually assert — not a raw mutant dump.

You can also nudge it: ask for a stronger mutation set ("be aggressive"), or point it at a specific
module or test framework if auto-detection guesses wrong.