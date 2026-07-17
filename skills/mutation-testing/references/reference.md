# mutation-testing — reference

Operational detail for the `mutation-testing` skill, loaded on demand. For the workflow see `SKILL.md`;
for the runner's own mechanics (module detection, Maven selection, compile policy) read the header
comment in `scripts/run.sh`.

## Configuration

Tool versions live in **`scripts/pitest-deps.pom`** (single source of truth — bump there to upgrade):

```xml

<properties>
    <pitest.version>1.25.7</pitest.version>
    <pitest.junit5.version>1.2.3</pitest.junit5.version>
</properties>
```

Everything is overridable per run via environment variables:

| Variable                | Default                   | Purpose                                                                                                                                                                                                                    |
|-------------------------|---------------------------|----------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------|
| `PITEST_VERSION`        | from `pitest-deps.pom`    | pitest release to use                                                                                                                                                                                                      |
| `PITEST_JUNIT5_VERSION` | from `pitest-deps.pom`    | pitest JUnit 5 plugin (must match the pitest plugin API)                                                                                                                                                                   |
| `PITEST_POM`            | `scripts/pitest-deps.pom` | path to an alternative dependency pom                                                                                                                                                                                      |
| `MVN`                   | auto                      | force a Maven executable, e.g. `MVN=mvn` to ignore the wrapper                                                                                                                                                             |
| `PITEST_MODULE_DIR`     | auto                      | skip module auto-detection and point at a module dir                                                                                                                                                                       |
| `PITEST_TEST_PLUGIN`    | `auto`                    | `auto` \| `junit5` \| `junit6` \| `junit4` — override framework detection                                                                                                                                                  |
| `PITEST_MUTATORS`       | `DEFAULTS`                | pitest `--mutators` group or list. Default `DEFAULTS` is pitest's built-in, less noisy set — fewer equivalent mutants to triage. Set `STRONGER` to surface more survivors, or `ALL` for everything (many more equivalents) |

The `junit-platform-launcher` version is **not** pinned — it is auto-derived from the project's own
JUnit Platform version at runtime, so it always matches (JUnit 5 and JUnit 6 alike).

## Troubleshooting

| Symptom                                             | Fix                                                                                                                                                        |
|-----------------------------------------------------|------------------------------------------------------------------------------------------------------------------------------------------------------------|
| `could not find source for '<class>'`               | pass the fully-qualified name, or run from inside the repo; non-JVM/Scala sources aren't located                                                           |
| `Could not find a valid Docker environment`         | the project's `test-compile` needs Docker (heavy step bound to the lifecycle); start the Docker daemon                                                     |
| `this looks like a Gradle project`                  | use the Gradle pitest plugin — this tool is Maven-only                                                                                                     |
| `no supported test framework on the classpath`      | not JUnit 4/5/6 or Spock 2; if detection is wrong, force `PITEST_TEST_PLUGIN=junit4\|junit5\|junit6`                                                       |
| `no ./mvnw wrapper found and no mvn on PATH`        | install Maven or add a wrapper; or set `MVN=/path/to/mvn`                                                                                                  |
| Coverage minion exits abnormally on JUnit 5 / Spock | ensure JUnit Platform is on the test classpath; a wildly mismatched `pitest.junit5.version` can break the launcher — reset it in `scripts/pitest-deps.pom` |
| Wrong module detected                               | set `PITEST_MODULE_DIR=/path/to/module`                                                                                                                    |

## Compatibility

Verified on **Java 21** (pitest 1.25.7 / junit5-plugin 1.2.3) against JUnit 4, JUnit 5 (Jupiter
5.12), JUnit 6 (Platform 6.0.0), and Spock 2.4 (multi-module) — with both the project wrapper and a
system `mvn`. The launcher is matched to each project's own platform version automatically.
