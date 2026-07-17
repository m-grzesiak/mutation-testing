#!/usr/bin/env bash
# Standalone pitest mutation-testing runner for any Java + Maven project.
#
# Resolves pitest and all its transitive dependencies into ~/.m2 on first run (via a throwaway
# helper pom) and NEVER edits the project pom. Auto-detects the Maven module, the Maven wrapper,
# and whether the module runs on JUnit 4 or JUnit Platform.
#
#   run.sh <TARGET_CLASSES> <TARGET_TESTS>
#
#   TARGET_CLASSES  FQN of the single production class to mutate,
#                   e.g. com.example.Money  (one class per run — not a glob or package)
#   TARGET_TESTS    FQN of the test that exercises it,
#                   e.g. com.example.MoneyTest
#
# Compile policy: `test-compile` runs unconditionally before every pitest run. Maven is
# incremental, so when nothing changed the cost is just Maven startup (a few seconds); in return
# an edit to either the production class OR its test is always reflected, with no stale-bytecode
# footgun and no need to remember a flag.
#
# Tool versions live in pitest-deps.pom next to this script (single source of truth; bump there).
# Env overrides (PITEST_VERSION, PITEST_MODULE_DIR, PITEST_TEST_PLUGIN, PITEST_MUTATORS, …) are
# documented in ../references/reference.md.
set -euo pipefail

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
PITEST_POM="${PITEST_POM:-$SCRIPT_DIR/pitest-deps.pom}"
[ -f "$PITEST_POM" ] || { echo "!! pitest dependency pom not found: $PITEST_POM" >&2; exit 1; }

PITEST_TEST_PLUGIN="${PITEST_TEST_PLUGIN:-auto}"
# default DEFAULTS (pitest's built-in, less noisy set — fewer equivalent mutants); see reference.md to override.
PITEST_MUTATORS="${PITEST_MUTATORS:-DEFAULTS}"
MUTATORS_ARG=(--mutators "$PITEST_MUTATORS")

[ $# -ge 2 ] || { echo "usage: run.sh <TARGET_CLASSES> <TARGET_TESTS>" >&2; exit 2; }
TARGET_CLASSES="$1"; TARGET_TESTS="$2"

# --- locate the module (dir with pom.xml + src/main + target) that owns the target class -------
SEARCH_ROOT="$(git rev-parse --show-toplevel 2>/dev/null || pwd)"
if [ -n "${PITEST_MODULE_DIR:-}" ]; then
  MODULE_DIR="$PITEST_MODULE_DIR"
else
  CLASS_REL="$(echo "$TARGET_CLASSES" | sed 's/[*].*//; s/[.]$//' | tr '.' '/')"
  SRC_FILE="$(find "$SEARCH_ROOT" -type f \( -name '*.java' -o -name '*.kt' -o -name '*.groovy' \) \
                -path "*/src/main/*/$CLASS_REL.*" 2>/dev/null | head -1)"
  [ -n "$SRC_FILE" ] || { echo "!! could not find source for '$TARGET_CLASSES' under $SEARCH_ROOT" >&2; exit 1; }
  d="$(dirname "$SRC_FILE")"
  while [ "$d" != "/" ] && [ "$(basename "$d")" != "src" ]; do d="$(dirname "$d")"; done
  MODULE_DIR="$(dirname "$d")"
fi
if [ ! -f "$MODULE_DIR/pom.xml" ]; then
  if compgen -G "$MODULE_DIR/build.gradle*" >/dev/null || compgen -G "$SEARCH_ROOT/build.gradle*" >/dev/null; then
    echo "!! this looks like a Gradle project — this tool supports Maven only." >&2
    echo "   For Gradle use the pitest plugin: https://github.com/szpak/gradle-pitest-plugin" >&2
  else
    echo "!! no pom.xml in $MODULE_DIR — this tool supports Maven projects only." >&2
  fi
  exit 1
fi

# --- decide HOW to run Maven -------------------------------------------------------------------
# Two independent questions:
#   WHERE: Maven reads .mvn/maven.config (often with a *relative* -s settings path) from the
#          project base dir, so it must run from there — true for ./mvnw AND system mvn alike.
#   WHAT:  the project wrapper if present (pins the version), else a system mvn, else give up.
# Force a specific executable with the MVN env var (e.g. MVN=mvn to ignore the wrapper).
find_up() { local n="$1" d="$2"; while [ "$d" != "/" ]; do [ -e "$d/$n" ] && { echo "$d"; return; }; d="$(dirname "$d")"; done; }

WRAPPER_DIR="$(find_up mvnw "$MODULE_DIR")"
MVN_CWD="$(find_up .mvn "$MODULE_DIR")"
[ -n "$MVN_CWD" ] || MVN_CWD="$WRAPPER_DIR"
[ -n "$MVN_CWD" ] || MVN_CWD="$MODULE_DIR"

if   [ -n "${MVN:-}" ]; then                     : # user forced an executable
elif [ -n "$WRAPPER_DIR" ] && [ -x "$WRAPPER_DIR/mvnw" ]; then MVN="$WRAPPER_DIR/mvnw"
elif command -v mvn >/dev/null;                 then MVN="mvn"
else echo "!! no ./mvnw wrapper found and no mvn on PATH — install Maven or add a wrapper" >&2; exit 1; fi
MVN_F=(-f "$MODULE_DIR/pom.xml")
mvn_run() { ( cd "$MVN_CWD" && "$MVN" "$@" ); }

CLASSES="$MODULE_DIR/target/classes"
TEST_CLASSES="$MODULE_DIR/target/test-classes"
WORK="$MODULE_DIR/target/pitest"
CP_FILE="$WORK/classpath.txt"
REPORT_DIR="$WORK/report"
mkdir -p "$WORK"
echo ">> module: $MODULE_DIR"
echo ">> maven:  $MVN  (run from $MVN_CWD)"

# 1. project test-scope classpath, cached until the module pom changes
if [ ! -f "$CP_FILE" ] || [ "$MODULE_DIR/pom.xml" -nt "$CP_FILE" ]; then
  echo ">> building project classpath (cached at $CP_FILE)"
  mvn_run -q dependency:build-classpath -Dmdep.includeScope=test -Dmdep.outputFile="$CP_FILE" "${MVN_F[@]}"
fi
PROJ_CP="$(cat "$CP_FILE")"

# 2. pick the test framework. It decides whether the JUnit Platform profile (pitest JUnit 5 plugin
#    + launcher) is activated when resolving pitest's classpath below.
TEST_PLUGIN_ARG=()
JP_VER="$(grep -o 'junit-platform-commons/[0-9][^/]*' "$CP_FILE" | head -1 | cut -d/ -f2 || true)"
USE_JUNIT5=0
case "$PITEST_TEST_PLUGIN" in
  junit5|junit6) USE_JUNIT5=1 ;;   # both run on the JUnit Platform → same pitest plugin
  junit4)        USE_JUNIT5=0 ;;
  auto)          [ -n "$JP_VER" ] && USE_JUNIT5=1 ;;
esac

# version-property overrides for the pom (empty unless the caller set the env vars)
VER_ARGS=()
[ -n "${PITEST_VERSION:-}" ]        && VER_ARGS+=("-Dpitest.version=$PITEST_VERSION")
[ -n "${PITEST_JUNIT5_VERSION:-}" ] && VER_ARGS+=("-Dpitest.junit5.version=$PITEST_JUNIT5_VERSION")

PROFILE_ARGS=()
if [ "$USE_JUNIT5" = 1 ]; then
  [ -n "$JP_VER" ] || { echo "!! junit5 requested but no junit-platform on the classpath" >&2; exit 1; }
  # pin the launcher to the project's own platform version so it matches the test engines
  PROFILE_ARGS=(-P junit-platform "-Djunit.platform.version=$JP_VER")
  TEST_PLUGIN_ARG=(--testPlugin junit5)
  echo ">> test framework: JUnit Platform ($JP_VER)"
else
  if [ "$PITEST_TEST_PLUGIN" = auto ] && ! grep -q '/junit/junit/[0-9]' "$CP_FILE"; then
    echo "!! no supported test framework on the classpath (JUnit Platform: JUnit 5/6 or Spock 2, or JUnit 4)." >&2
    echo "   pitest here does not support TestNG or other engines." >&2
    echo "   If detection is wrong, force it with PITEST_TEST_PLUGIN=junit4 (or junit5/junit6)." >&2
    exit 1
  fi
  echo ">> test framework: JUnit 4 (pitest built-in)"
fi

# 3. resolve pitest's full classpath from the skill's dependency pom (captures pitest's transitive
#    deps, e.g. commons-text for the XML report). Cached; rebuilt if the pom or the version set changes.
PITEST_CP_FILE="$WORK/pitest-classpath.txt"
KEY="${PITEST_VERSION:-}|${PITEST_JUNIT5_VERSION:-}|$JP_VER|$USE_JUNIT5"
if [ ! -f "$PITEST_CP_FILE" ] || [ "$PITEST_POM" -nt "$PITEST_CP_FILE" ] \
   || [ "$(cat "$WORK/pitest-classpath.key" 2>/dev/null || true)" != "$KEY" ]; then
  echo ">> resolving pitest classpath (downloads pitest + its deps on first use)"
  mvn_run -q dependency:build-classpath -Dmdep.outputFile="$PITEST_CP_FILE" \
    -f "$PITEST_POM" ${VER_ARGS[@]+"${VER_ARGS[@]}"} ${PROFILE_ARGS[@]+"${PROFILE_ARGS[@]}"}
  echo "$KEY" > "$WORK/pitest-classpath.key"
fi
PITEST_CP="$(cat "$PITEST_CP_FILE")"

# 4. compile — always, so pitest mutates fresh bytecode of BOTH the production class and its test.
#    Maven is incremental: unchanged sources are skipped, so the cost when nothing changed is just
#    Maven startup. This removes the stale-bytecode footgun where an edited-but-already-compiled
#    class or test would be silently ignored (existence checks can't see staleness; Maven can).
echo ">> test-compile"
mvn_run -q test-compile "${MVN_F[@]}"

# 5. run pitest standalone
SRC_DIRS=""
for s in src/main/java src/main/kotlin src/main/groovy; do
  [ -d "$MODULE_DIR/$s" ] && SRC_DIRS="${SRC_DIRS:+$SRC_DIRS,}$MODULE_DIR/$s"
done

FULL_CP="$CLASSES:$TEST_CLASSES:$PITEST_CP:$PROJ_CP"
CP_COMMA="$(echo "$FULL_CP" | tr ':' ',')"

echo ">> pitest: mutate [$TARGET_CLASSES]  tests [$TARGET_TESTS]"
java -cp "$FULL_CP" org.pitest.mutationtest.commandline.MutationCoverageReport \
  --classPath "$CP_COMMA" \
  --targetClasses "$TARGET_CLASSES" \
  --targetTests "$TARGET_TESTS" \
  --sourceDirs "$SRC_DIRS" \
  --reportDir "$REPORT_DIR" \
  --outputFormats XML \
  ${TEST_PLUGIN_ARG[@]+"${TEST_PLUGIN_ARG[@]}"} \
  "${MUTATORS_ARG[@]}" \
  --threads 4

echo ">> XML report: $REPORT_DIR/mutations.xml"

# --- surface the survivors (one <mutation> per line) so the caller interprets, not parses --------
SURVIVORS="$(grep -E "status='(SURVIVED|NO_COVERAGE)'" "$REPORT_DIR/mutations.xml" 2>/dev/null || true)"
if [ -z "$SURVIVORS" ]; then
  echo ">> SURVIVORS: none — every covered mutant was killed."
else
  echo ">> SURVIVORS ($(printf '%s\n' "$SURVIVORS" | grep -c .)) — the deliverable; interpret the behavior each leaves unasserted:"
  printf '%s\n' "$SURVIVORS"
fi
