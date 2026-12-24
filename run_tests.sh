#!/bin/sh
# Tests must never make live API calls, even with a real .env present.
export CC_FORCE_OFFLINE=1
set -e

# Default: functional categories affected by the diff against origin/main.
# --base REF, --include CATEGORY: select a diff, explicitly adding requested suites.
# --category CATEGORY / --test tests/...gd: run an explicit category or file.
# TEST_PROCESSES=N: that many Godots at once, each with its share of the scripts.
# --fast: the kernel categories and ledger3d, without the played scenarios (gameplay) and campaigns (simulation).
if [ "${1:-}" = --fast ]; then
  shift
  set -- --category kernel-core --category kernel-economy --category kernel-military --category ledger3d "$@"
fi
SELECTED_FILES=$(python3 tools/select_gut_tests.py "$@" --format files)
if [ -z "$SELECTED_FILES" ]; then
  echo "No GUT scripts selected; Godot not started."
  exit 0
fi
SELECT_ARG="-gtest=$(printf '%s\n' "$SELECTED_FILES" | sed 's#^#res://#' | paste -sd, -)"
SELECTED_COUNT=$(printf '%s\n' "$SELECTED_FILES" | wc -l | tr -d ' ')
echo "Selected $SELECTED_COUNT GUT scripts:"
printf '%s\n' "$SELECTED_FILES"

# $GODOT overrides the Godot binary (the cloud SessionStart hook sets it).
GODOT="${GODOT:-/Applications/Godot.app/Contents/MacOS/Godot}"

# Per Godot phase, including import. Python's standard library works on macOS
# and Linux without requiring GNU timeout. Override for an intentionally long run.
TEST_TIMEOUT_SECONDS="${TEST_TIMEOUT_SECONDS:-2700}"
TEST_OUTPUT="/tmp/gut_test_output_$$.txt"
# GUT's JUnit report: each suite's time, printed below as `suite_time` lines that
# tools/suite_times.py reads back into tests/suite_times.json (how the scripts are dealt).
JUNIT_OUTPUT="/tmp/gut_junit_$$.xml"
KEEP_TEST_OUTPUT=0
trap '[ "$KEEP_TEST_OUTPUT" = 1 ] || rm -f "$TEST_OUTPUT"; rm -f "$JUNIT_OUTPUT"' EXIT

# Import assets headless. Exit code 134 (SIGABRT on macOS) is expected due to a Godot
# shutdown issue, but the import completes successfully before the crash. Exit code 0
# is also acceptable (no crash on other platforms). Show diagnostics on real failure.
code=0
if [ "${IMPORT:-1}" = 1 ]; then
  python3 tools/run_with_timeout.py "$TEST_TIMEOUT_SECONDS" "$GODOT" --headless --path . --import || code=$?
fi
if [ "$code" != "0" ] && [ "$code" != "134" ]; then
  echo "import failed with exit code $code" >&2
  exit "$code"
fi

# Every script must compile, not only the selected tests: GUT parses only what
# it runs, so a narrow selection would pass over a parse error elsewhere that
# CI's full matrix then meets, one error a round.
# tools/parse_all.gd loads every .gd under scripts/, tests/ and tools/.
# PARSE_ALL=0 leaves it out: in CI one job of a run does it for all.
code=0
if [ "${PARSE_ALL:-1}" = 1 ]; then
  python3 tools/run_with_timeout.py "$TEST_TIMEOUT_SECONDS" "$GODOT" --headless --path . \
    -s tools/parse_all.gd > "$TEST_OUTPUT" 2>&1 || code=$?
fi
if [ "$code" = 124 ]; then
  cat "$TEST_OUTPUT"
  KEEP_TEST_OUTPUT=1
  echo "FATAL: Parse check deadline exceeded; output preserved at $TEST_OUTPUT" >&2
  exit 124
fi
if [ "$code" != "0" ]; then
  cat "$TEST_OUTPUT"
  echo "FATAL: not every script compiles (tools/parse_all.gd, exit $code)"
  exit 1
fi
[ "${PARSE_ALL:-1}" != 1 ] || grep "^parse_all:" "$TEST_OUTPUT" || true

# Side by side: this script once for each part, so every gate below holds for each
# Godot by itself. The import and the parse check are done.
PROCESSES="${TEST_PROCESSES:-1}"
[ "$PROCESSES" -le "$SELECTED_COUNT" ] || PROCESSES="$SELECTED_COUNT"
if [ "$PROCESSES" -gt 1 ]; then
  for part in $(seq "$PROCESSES"); do
    echo "TEST_PROCESSES=1 IMPORT=0 PARSE_ALL=0 ./run_tests.sh $* --part $part/$PROCESSES"
  done | python3 tools/side_by_side.py --jobs "$PROCESSES"
  exit
fi

# Run tests. Redirect (not pipe) to a file so we can capture Godot/GUT's own
# exit code: piping into `tee` under /bin/sh yields the pipeline's status,
# which is tee's exit code, not Godot's — a red suite would exit 0.
code=0
python3 tools/run_with_timeout.py "$TEST_TIMEOUT_SECONDS" "$GODOT" --headless --path . \
  -s addons/gut/gut_cmdln.gd "$SELECT_ARG" -ginclude_subdirs -gpre_run_script=res://tests/pre_run.gd -gpost_run_script=res://tests/post_run.gd -gjunit_xml_file="$JUNIT_OUTPUT" -gexit > "$TEST_OUTPUT" 2>&1 || code=$?
cat "$TEST_OUTPUT"
if [ -s "$JUNIT_OUTPUT" ]; then
  python3 tools/suite_times.py --print "$JUNIT_OUTPUT" || true
  python3 tools/daily_report.py --failed "$JUNIT_OUTPUT" || true
fi
if [ "$code" = 124 ]; then
  KEEP_TEST_OUTPUT=1
  echo "FATAL: Test deadline exceeded; output preserved at $TEST_OUTPUT" >&2
  exit 124
fi

# GUT silently SKIPS a test script that fails to parse ("Ignoring script ...
# because it does not extend GutTest") and still reports the suite green.
# Treat any skipped script, and any mismatch between the selected test
# scripts and those GUT ran, as fatal.
if grep -q "Ignoring script" "$TEST_OUTPUT"; then
  echo ""
  echo "FATAL: GUT ignored a test script (parse error?):"
  grep "Ignoring script" "$TEST_OUTPUT"
  exit 1
fi
DISK_SCRIPTS="$SELECTED_COUNT"
RAN_SCRIPTS=$(grep "^Scripts" "$TEST_OUTPUT" | awk '{print $NF}')
if [ "$DISK_SCRIPTS" != "$RAN_SCRIPTS" ]; then
  echo ""
  echo "FATAL: $DISK_SCRIPTS selected test scripts but GUT ran $RAN_SCRIPTS"
  exit 1
fi

# Validate error count. The gdai-mcp-plugin-godot GExtension registers native
# classes (GDAIBaseTool, GDAIConfig, ...) at engine startup; headless, GUT's
# stubber builds a class database over every global class and fails to parse
# the dynamic script that references them, twice. Those 2 errors are
# unavoidable without modifying the closed-source binary, so the suite expects
# exactly 2 while the extension is installed and exactly 0 without it (the
# binaries are git-ignored, so a fresh clone has none). Any other count means
# new errors or broken tests. GUT omits the line when there are none.
EXPECTED_ERRORS=0
[ -f addons/gdai-mcp-plugin-godot/gdai_mcp_plugin.gdextension ] && EXPECTED_ERRORS=2
ERROR_COUNT=$(grep "^Errors" "$TEST_OUTPUT" | awk '{print $NF}')
[ -z "$ERROR_COUNT" ] && ERROR_COUNT=0
if [ "$ERROR_COUNT" != "$EXPECTED_ERRORS" ]; then
  echo ""
  echo "FATAL: Unexpected error count: $ERROR_COUNT (expected $EXPECTED_ERRORS)"
  echo "       Check for new errors or broken tests"
  exit 1
fi

# GUT does not count a runtime SCRIPT ERROR: a test that dies partway (an
# engine assert, a bad key on a result) stops at that line and is still
# reported as passing on the asserts it made before:
# test_building_needs_a_free_slot_and_can_be_pulled_down, dying on its
# first build ("An abbey needs a chapel standing first"), passed with 1
# assert of 21. So any SCRIPT ERROR is fatal unless its location is on this
# allow-list, one res://path:line per line, each with its reason:
#   res://addons/gut/gut_loader.gd:35 — GUT's own loader reads an unset
#     project setting into a bool at startup, once per run, before any test.
SCRIPT_ERROR_ALLOW="res://addons/gut/gut_loader.gd:35"
# While the gdai-mcp-plugin-godot extension is installed (the same condition
# as EXPECTED_ERRORS=2 above), the class-database probing behind those 2
# errors also prints ~100 SCRIPT ERRORs (98 measured), all
# before any test runs: the dynamic script listing every class fails to
# parse on each GDAI* native class ('Identifier "GDAI..." not declared', at
# gut_dynamic_script_N.gd; 96 lines), and stubber.gd:35 then calls new() on
# the int error code it got back instead of a script (2 lines). They are the probe failing, not a test aborting, so
# they are allowed by their whole message — only then; without the
# extension the gate stays strict and any such line is fatal. Each is one
# extended regex over the joined "SCRIPT ERROR: <message> at: <where>" line.
SCRIPT_ERROR_ALLOW_GDAI='^SCRIPT ERROR: Parse Error: Identifier "GDAI[A-Za-z0-9_]*" not declared in the current scope\. at: GDScript::reload \(res://addons/gut/not_a_real_file/gut_dynamic_script_[0-9]+\.gd:[0-9]+\)$'"
^SCRIPT ERROR: Invalid call\. Nonexistent function 'new' in base 'int'\. at: _make_crazy_dynamic_over_engineered_class_db_hash \(res://addons/gut/stubber\.gd:35\)$"
UNEXPECTED=$(awk '/SCRIPT ERROR:/ { msg = $0; getline; sub(/^[ \t]+/, ""); print msg " " $0 }' "$TEST_OUTPUT" \
  | grep -v -F "$(printf '%s\n' "$SCRIPT_ERROR_ALLOW" | sed 's/.*/(&)/')" || true)
if [ -n "$UNEXPECTED" ] && [ "$EXPECTED_ERRORS" = "2" ]; then
  UNEXPECTED=$(printf '%s\n' "$UNEXPECTED" | grep -v -E "$SCRIPT_ERROR_ALLOW_GDAI" || true)
fi
if [ -n "$UNEXPECTED" ]; then
  echo ""
  echo "FATAL: SCRIPT ERROR outside the allow-list (a test may have aborted partway):"
  echo "$UNEXPECTED"
  exit 1
fi

# GUT sets a nonzero exit code when any test fails (see
# addons/gut/gui/GutRunner.gd:_handle_quit). Propagate it so a red suite
# fails the script.
if [ "$code" != "0" ]; then
  echo ""
  echo "FATAL: GUT exited with code $code (test failures)"
  exit "$code"
fi
