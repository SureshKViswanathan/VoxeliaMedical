#!/usr/bin/env python3
# SPDX-License-Identifier: MIT
"""Dependency-only consolidation successor; replay historical checks at their commit."""
from __future__ import annotations

import json
import subprocess
import sys
import tempfile
from pathlib import Path

ROOT = Path(__file__).resolve().parents[1]
BASE = "ce72fe8a18e79968076efad52d5cbbe48db2e17d"
CORE = "9fdf19d2e481992b831933681fd69d72508678da"
PREVIOUS_CORE = "376d703bc2eae3c8ddd1a6d92cc1121c8589b7a9"
RECORD = "Governance/CONSOLIDATION_SCALAR_STAGE_ALIGNMENT.json"
ALLOWED = {
    "AGENTS.md", "Package.swift", "Package.resolved", "Scripts/conformance.sh",
    "Scripts/check_consolidation_scalar_stage_alignment.py",
    "Scripts/Tests/test_check_consolidation_scalar_stage_alignment.py", RECORD,
}


def command(root: Path, *args: str) -> subprocess.CompletedProcess:
    return subprocess.run(args, cwd=root, capture_output=True, text=True, timeout=300)


def previous(root: Path, path: str) -> str:
    result = command(root, "git", "show", BASE + ":" + path)
    if result.returncode:
        raise ValueError("missing predecessor file: " + path)
    return result.stdout


def manifest_errors(before: str, after: str) -> list[str]:
    expected = before.replace(PREVIOUS_CORE, CORE)
    return [] if before.count(PREVIOUS_CORE) == 1 and after == expected else [
        "dependency-only manifest differs beyond the exact Core revision"]


def lock_errors(before: dict, after: dict) -> list[str]:
    pins = before["pins"]
    matches = [p for p in pins if p["identity"] == "voxeliacore"]
    if len(matches) != 1 or matches[0]["state"] != {"revision": PREVIOUS_CORE}:
        return ["predecessor Core lock differs"]
    matches[0]["state"] = {"revision": CORE}
    return [] if after.get("pins") == pins and after.get("version") == before["version"] else [
        "resolved dependency identity, location or revision differs"]


def evaluate(root: Path, replay: bool) -> list[str]:
    errors = []
    if command(root, "git", "merge-base", "--is-ancestor", BASE, "HEAD").returncode:
        errors.append("predecessor is not retained")
    diff = command(root, "git", "diff", "--name-only", BASE, "--")
    untracked = command(root, "git", "ls-files", "--others", "--exclude-standard")
    if diff.returncode or untracked.returncode:
        errors.append("change inventory unavailable")
    changed = set(diff.stdout.splitlines() + untracked.stdout.splitlines())
    if changed - ALLOWED:
        errors.append("dependency-only scope exceeded: " + str(sorted(changed - ALLOWED)))
    for path in ALLOWED:
        if not (root / path).is_file():
            errors.append("required file missing: " + path)
    errors.extend(manifest_errors(previous(root, "Package.swift"), (root / "Package.swift").read_text()))
    errors.extend(lock_errors(json.loads(previous(root, "Package.resolved")),
                             json.loads((root / "Package.resolved").read_text())))
    record = json.loads((root / RECORD).read_text())
    if record != {
        "schemaVersion": 1, "milestone": "VOX-CONSOLIDATION-2026-09-08",
        "authority": "Owner-adopted unified architecture milestone",
        "baseCommit": BASE, "coreRevision": CORE,
        "scope": "dependency-only; Medical source, presets and tests unchanged; permits coherent scalar-stage qualification",
        "acceptanceClaim": False, "releaseClaim": False,
    }:
        errors.append("successor record differs")
    if replay:
        with tempfile.TemporaryDirectory(prefix="voxelia-alignment-predecessor-") as directory:
            clone = Path(directory) / "source"
            if command(root, "git", "clone", "--quiet", "--no-local", "--no-checkout", str(root), str(clone)).returncode:
                return errors + ["predecessor clone failed"]
            if command(clone, "git", "checkout", "--quiet", "--detach", BASE).returncode:
                return errors + ["predecessor checkout failed"]
            for args in (
                [sys.executable, "Scripts/check_consolidation_reformat.py", "conformance"],
                [sys.executable, "-m", "unittest", "discover", "-s", "Scripts/Tests",
                 "-p", "test_check_consolidation_reformat.py"],
            ):
                if command(clone, *args).returncode:
                    errors.append("exact predecessor conformance or mutation tests failed")
    return errors


def main() -> int:
    if sys.argv[1:] not in (["lint"], ["conformance"]):
        return 2
    try:
        errors = evaluate(ROOT, replay=sys.argv[1] == "conformance")
    except (OSError, ValueError, KeyError, subprocess.TimeoutExpired) as error:
        print(json.dumps({"status": "blocked", "reason": str(error)}))
        return 2
    print(json.dumps({"gate": "consolidation-scalar-stage-alignment", "status": "fail" if errors else "pass",
                      "errors": errors, "coreRevision": CORE}))
    return 1 if errors else 0


if __name__ == "__main__":
    raise SystemExit(main())
