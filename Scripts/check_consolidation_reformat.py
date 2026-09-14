#!/usr/bin/env python3
# SPDX-License-Identifier: MIT
"""Medical reformat successor; preserve and replay the dependency-only baseline."""
from __future__ import annotations

import json
import re
import subprocess
import sys
import tempfile
from pathlib import Path

ROOT = Path(__file__).resolve().parents[1]
BASE = "bbcbe31f45993e23206e09d85173e5a53bb2b4ca"
CORE = "376d703bc2eae3c8ddd1a6d92cc1121c8589b7a9"
PREVIOUS_CORE = "cf79fea7ec4a244d069f7ef8fc274c5662c020e0"
SOURCE = "Sources/VoxeliaMedical/MedicalReformatPlan.swift"
RECORD = "Governance/CONSOLIDATION_REFORMAT_PLAN.json"
ALLOWED = {
    "AGENTS.md", "Package.swift", "Package.resolved", "Scripts/conformance.sh",
    "Scripts/check_consolidation_reformat.py", "Scripts/Tests/test_check_consolidation_reformat.py",
    SOURCE, RECORD, "Tests/VoxeliaMedicalTests/MedicalReformatPlanTests.swift",
}


def command(root: Path, *args: str) -> subprocess.CompletedProcess:
    return subprocess.run(args, cwd=root, capture_output=True, text=True, timeout=300)


def previous(root: Path, path: str) -> str:
    result = command(root, "git", "show", BASE + ":" + path)
    if result.returncode:
        raise ValueError("missing predecessor file: " + path)
    return result.stdout


def source_errors(source: str) -> list[str]:
    errors = []
    if set(re.findall(r"(?m)^\s*import\s+(\w+)", source)) != {"VoxeliaCore", "VoxeliaSpatial", "VoxeliaImaging"}:
        errors.append("reformat source owner boundary differs")
    for token in ("public struct MedicalReformatSource", "public struct MedicalPlanePrescription",
                  "public struct MedicalSlabPrescription", "public struct MedicalReformatPlan",
                  "try field.requireSourceVolume()", "try source.field.requireSourceVolume()",
                  "source.coordinateSpaceIdentity == prescription.coordinateSpaceIdentity",
                  "source.convention == prescription.convention",
                  "request = try ScalarGridSamplingRequest(", "values: .pipeline(source.valuePipeline)",
                  "count <= maximumSamples", "// SPDX-License-Identifier: MIT", "#if !arch(arm64)"):
        if token not in source:
            errors.append("reformat contract missing: " + token)
    for token in ("storedInteger(", "ScalarVolumeSampler", "ScalarGridSampling.execute", "MTLBuffer", "RenderSession"):
        if token in source:
            errors.append("execution embedded in Medical: " + token)
    return errors


def evaluate(root: Path, replay: bool) -> list[str]:
    errors = []
    if command(root, "git", "merge-base", "--is-ancestor", BASE, "HEAD").returncode:
        errors.append("predecessor is not retained")
    delta = command(root, "git", "diff", "--name-only", BASE, "--")
    untracked = command(root, "git", "ls-files", "--others", "--exclude-standard")
    if delta.returncode or untracked.returncode:
        errors.append("change inventory unavailable")
    changed = set(delta.stdout.splitlines() + untracked.stdout.splitlines())
    if changed - ALLOWED:
        errors.append("change outside reformat successor scope")
    if any(not (root / path).is_file() for path in ALLOWED):
        errors.append("required successor file missing")
    before = previous(root, "Package.swift")
    if before.count(PREVIOUS_CORE) != 1 or (root / "Package.swift").read_text() != before.replace(PREVIOUS_CORE, CORE):
        errors.append("manifest differs beyond exact Core pin")
    before_lock = json.loads(previous(root, "Package.resolved"))
    after_lock = json.loads((root / "Package.resolved").read_text())
    matches = [p for p in before_lock["pins"] if p["identity"] == "voxeliacore"]
    if len(matches) != 1 or matches[0]["state"] != {"revision": PREVIOUS_CORE}:
        errors.append("predecessor Core lock differs")
    else:
        matches[0]["state"] = {"revision": CORE}
        if before_lock["pins"] != after_lock["pins"] or before_lock["version"] != after_lock["version"]:
            errors.append("exact dependency closure differs")
    errors.extend(source_errors((root / SOURCE).read_text()))
    record = json.loads((root / RECORD).read_text())
    if (record.get("baseCommit") != BASE or record.get("coreRevision") != CORE
            or record.get("sourceCopiedFromLegacy") is not False or record.get("qualificationClaim") is not False):
        errors.append("reformat successor record differs")
    if replay:
        with tempfile.TemporaryDirectory(prefix="medical-reformat-predecessor-") as directory:
            clone = Path(directory) / "source"
            if command(root, "git", "clone", "--quiet", "--no-local", "--no-checkout", str(root), str(clone)).returncode:
                return errors + ["predecessor clone failed"]
            if command(clone, "git", "checkout", "--quiet", "--detach", BASE).returncode:
                return errors + ["predecessor checkout failed"]
            for args in (
                [sys.executable, "Scripts/check_consolidation_alignment.py", "conformance"],
                [sys.executable, "-m", "unittest", "discover", "-s", "Scripts/Tests", "-p", "test_check_consolidation_alignment.py"],
            ):
                if command(clone, *args).returncode:
                    errors.append("exact predecessor checker or mutation tests failed")
    return errors


def main() -> int:
    if sys.argv[1:] not in (["lint"], ["conformance"]):
        return 2
    try:
        errors = evaluate(ROOT, replay=sys.argv[1] == "conformance")
    except (OSError, ValueError, KeyError, subprocess.TimeoutExpired) as error:
        print(json.dumps({"status": "blocked", "reason": type(error).__name__}))
        return 2
    print(json.dumps({"gate": "consolidation-medical-reformat", "status": "fail" if errors else "pass",
                      "errors": errors, "coreRevision": CORE}))
    return 1 if errors else 0


if __name__ == "__main__":
    raise SystemExit(main())
