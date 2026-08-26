#!/bin/sh

set -u

ROOT=$(CDPATH= cd -- "$(dirname -- "$0")/.." && pwd)
OUTPUT="$ROOT/.build/ph00/build.json"
mkdir -p "$(dirname -- "$OUTPUT")"

status="failed"
reason="swift_build_failed"
exit_code=1

if grep -Fq "CORE_REVISION_PLACEHOLDER" "$ROOT/Package.swift"; then
    status="blocked"
    reason="core_revision_placeholder_not_replaced"
    exit_code=2
elif swift build --package-path "$ROOT" --build-tests; then
    status="passed"
    reason="swift_build_and_test_targets_compiled"
    exit_code=0
fi

printf '{\n  "schemaVersion": "1.0.0",\n  "command": "build",\n  "phase": "PH-00",\n  "status": "%s",\n  "reason": "%s",\n  "exitCode": %s\n}\n' \
    "$status" "$reason" "$exit_code" > "$OUTPUT"

exit "$exit_code"
