#!/bin/sh

set -u

ROOT=$(CDPATH= cd -- "$(dirname -- "$0")/.." && pwd)
OUTPUT="$ROOT/.build/ph10/lint.json"
mkdir -p "$(dirname -- "$OUTPUT")"

manifest_code=0
boundary_code=0
repository_code=0

swift package --package-path "$ROOT" dump-package >/dev/null || manifest_code=$?
python3 "$ROOT/Scripts/medical_boundary.py" --self-test || boundary_code=$?
python3 "$ROOT/Scripts/repository_lint.py" || repository_code=$?

if [ "$manifest_code" -eq 0 ] &&
    [ "$boundary_code" -eq 0 ] &&
    [ "$repository_code" -eq 0 ]; then
    status="passed"
    exit_code=0
else
    status="failed"
    exit_code=1
fi

printf '{\n  "schemaVersion": "1.0.0",\n  "command": "lint",\n  "phase": "PH-10",\n  "status": "%s",\n  "components": {\n    "manifestParseExitCode": %s,\n    "medicalBoundaryExitCode": %s,\n    "repositoryLintExitCode": %s\n  }\n}\n' \
    "$status" "$manifest_code" "$boundary_code" "$repository_code" > "$OUTPUT"

exit "$exit_code"
