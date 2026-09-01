#!/bin/sh

set -u
export PYTHONDONTWRITEBYTECODE=1

ROOT=$(CDPATH= cd -- "$(dirname -- "$0")/.." && pwd)
OUTPUT="$ROOT/.build/ph10/conformance.json"
mkdir -p "$(dirname -- "$OUTPUT")"

repin_check_code=0
repin_self_test_code=0
python3 "$ROOT/Scripts/check_wlvoi_medical_core_repin.py" conformance || repin_check_code=$?
python3 -m unittest discover \
    -s "$ROOT/Scripts/Tests" \
    -p "test_check_wlvoi_medical_core_repin.py" || repin_self_test_code=$?

if [ "$repin_check_code" -eq 0 ] && \
   [ "$repin_self_test_code" -eq 0 ]; then
    status="passed"
    exit_code=0
else
    status="failed"
    exit_code=1
fi

printf '{\n  "schemaVersion": "1.0.0",\n  "command": "conformance",\n  "phase": "WLVOI-04A",\n  "status": "%s",\n  "description": "WLVOI-04A exact Core dependency repin with immutable WLVOI-04 and historical D92 replay",\n  "components": {\n    "medicalCoreRepinConformanceExitCode": %s,\n    "medicalCoreRepinCheckerSelfTestExitCode": %s\n  }\n}\n' \
    "$status" "$repin_check_code" "$repin_self_test_code" > "$OUTPUT"

exit "$exit_code"
