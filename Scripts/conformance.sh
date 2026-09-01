#!/bin/sh

set -u

ROOT=$(CDPATH= cd -- "$(dirname -- "$0")/.." && pwd)
OUTPUT="$ROOT/.build/ph10/conformance.json"
mkdir -p "$(dirname -- "$OUTPUT")"

check_code=0
self_test_code=0
python3 "$ROOT/Scripts/check_wlvoi_medical.py" conformance || check_code=$?
python3 -m unittest discover \
    -s "$ROOT/Scripts/Tests" \
    -p "test_check_wlvoi_medical.py" || self_test_code=$?

if [ "$check_code" -eq 0 ] && [ "$self_test_code" -eq 0 ]; then
    status="passed"
    exit_code=0
else
    status="failed"
    exit_code=1
fi

printf '{\n  "schemaVersion": "1.0.0",\n  "command": "conformance",\n  "phase": "WLVOI-04",\n  "status": "%s",\n  "description": "WLVOI-04 successor conformance with exact historical D92 Medical replay and entry-checker byte qualification",\n  "components": {\n    "medicalSuccessorConformanceExitCode": %s,\n    "medicalSuccessorCheckerSelfTestExitCode": %s\n  }\n}\n' \
    "$status" "$check_code" "$self_test_code" > "$OUTPUT"

exit "$exit_code"
