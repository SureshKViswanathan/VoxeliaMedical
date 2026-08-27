#!/bin/sh

set -u

ROOT=$(CDPATH= cd -- "$(dirname -- "$0")/.." && pwd)
OUTPUT="$ROOT/.build/ph10/conformance.json"
mkdir -p "$(dirname -- "$OUTPUT")"

check_code=0
python3 "$ROOT/Scripts/check_conformance.py" || check_code=$?

if [ "$check_code" -eq 0 ]; then
    status="passed"
    exit_code=0
else
    status="failed"
    exit_code=1
fi

printf '{\n  "schemaVersion": "1.0.0",\n  "command": "conformance",\n  "phase": "PH-10",\n  "status": "%s",\n  "components": {\n    "medicalConformanceExitCode": %s\n  }\n}\n' \
    "$status" "$check_code" > "$OUTPUT"

exit "$exit_code"
