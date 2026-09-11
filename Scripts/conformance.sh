#!/bin/sh

set -u
export PYTHONDONTWRITEBYTECODE=1

ROOT=$(CDPATH= cd -- "$(dirname -- "$0")/.." && pwd)
OUTPUT="$ROOT/.build/ph10/conformance.json"
mkdir -p "$(dirname -- "$OUTPUT")"

brain_check_code=0
brain_self_test_code=0
python3 "$ROOT/Scripts/check_consolidation_world_coordinate_precision_alignment.py" conformance || brain_check_code=$?
python3 -m unittest discover \
    -s "$ROOT/Scripts/Tests" \
    -p "test_check_consolidation_world_coordinate_precision_alignment.py" || brain_self_test_code=$?

if [ "$brain_check_code" -eq 0 ] && \
   [ "$brain_self_test_code" -eq 0 ]; then
    status="passed"
    exit_code=0
else
    status="failed"
    exit_code=1
fi

printf '{\n  "schemaVersion": "1.0.0",\n  "command": "conformance",\n  "phase": "VOX-CONSOLIDATION-001",\n  "status": "%s",\n  "description": "Medical viewport applicability and exact Core geometry alignment with immutable predecessor replay",\n  "components": {\n    "medicalBrainPresetConformanceExitCode": %s,\n    "medicalBrainPresetCheckerSelfTestExitCode": %s\n  }\n}\n' \
    "$status" "$brain_check_code" "$brain_self_test_code" > "$OUTPUT"

exit "$exit_code"
