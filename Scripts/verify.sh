#!/bin/sh

set -u

ROOT=$(CDPATH= cd -- "$(dirname -- "$0")/.." && pwd)
OUTPUT="$ROOT/.build/ph10/verify.json"
mkdir -p "$(dirname -- "$OUTPUT")"

lint_code=0
conformance_code=0
build_code=0
test_code=0

"$ROOT/Scripts/lint.sh" || lint_code=$?
"$ROOT/Scripts/conformance.sh" || conformance_code=$?
"$ROOT/Scripts/build.sh" || build_code=$?
"$ROOT/Scripts/test.sh" || test_code=$?

if [ "$lint_code" -eq 0 ] &&
    [ "$conformance_code" -eq 0 ] &&
    [ "$build_code" -eq 0 ] &&
    [ "$test_code" -eq 0 ]; then
    status="passed"
    exit_code=0
elif [ "$lint_code" -eq 1 ] ||
    [ "$conformance_code" -eq 1 ] ||
    [ "$build_code" -eq 1 ] ||
    [ "$test_code" -eq 1 ]; then
    status="failed"
    exit_code=1
else
    status="blocked"
    exit_code=2
fi

printf '{\n  "schemaVersion": "1.0.0",\n  "command": "verify",\n  "phase": "PH-10",\n  "status": "%s",\n  "components": {\n    "lintExitCode": %s,\n    "conformanceExitCode": %s,\n    "buildExitCode": %s,\n    "testExitCode": %s\n  }\n}\n' \
    "$status" "$lint_code" "$conformance_code" "$build_code" "$test_code" > "$OUTPUT"

exit "$exit_code"
