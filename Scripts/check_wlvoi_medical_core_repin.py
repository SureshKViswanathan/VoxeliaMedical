#!/usr/bin/env python3
# SPDX-License-Identifier: MIT
"""Fail-closed checker for the WLVOI-04A exact Core dependency repin."""

from __future__ import annotations

import hashlib
import json
import subprocess
import sys
import tempfile
from pathlib import Path
from typing import Any


ROOT = Path(__file__).resolve().parent.parent
BASE_COMMIT = "68e1277c0209e805f944588dbe1ffbd53ff5f9d7"
BASE_TREE = "0acf64b0411cc5ecc023ff3d6fd8c52b60a5306a"
PREDECESSOR_CORE_COMMIT = "1caeaef93dc637aa6727004b1c67df9da9661ddb"
CORE_COMMIT = "15c063e386f2647f2a6d8959e91ef41068739d53"
CORE_TREE = "4a84d31edb6aad385131330714ad79178db815cb"
CORE_URL = "https://github.com/Raster-Lab/VoxeliaCore.git"
ORIGIN_HASH = "218f16097013a1567878662cca51456f4d33051a4c6ef4012f78e0f065482eaf"
GOVERNANCE = "Governance/POST_PH12_WLVOI_MEDICAL_CORE_REPIN.json"
GOVERNANCE_SHA256 = "18ea507a702b46cfe9f572b8a31414dceee8eb22020c785c4858da3376b3f2f7"
EXPECTED_INVENTORY = {
    ("M", "AGENTS.md"),
    ("A", GOVERNANCE),
    ("M", "Package.resolved"),
    ("M", "Package.swift"),
    ("M", "Scripts/conformance.sh"),
    ("A", "Scripts/check_wlvoi_medical_core_repin.py"),
    ("A", "Scripts/Tests/test_check_wlvoi_medical_core_repin.py"),
    ("M", "THIRD_PARTY_NOTICES.md"),
}


def command(root: Path, *arguments: str) -> subprocess.CompletedProcess[bytes]:
    return subprocess.run(arguments, cwd=root, capture_output=True, check=False)


def sha256(data: bytes) -> str:
    return hashlib.sha256(data).hexdigest()


def load_json(relative: str, root: Path = ROOT) -> Any:
    return json.loads((root / relative).read_text(encoding="utf-8"))


def governance_errors(root: Path = ROOT) -> list[str]:
    errors: list[str] = []
    path = root / GOVERNANCE
    if not path.is_file():
        return ["WLVOI Medical Core-repin governance is missing"]
    if sha256(path.read_bytes()) != GOVERNANCE_SHA256:
        return ["WLVOI Medical Core-repin governance differs"]
    try:
        payload = load_json(GOVERNANCE, root)
    except json.JSONDecodeError:
        return ["WLVOI Medical Core-repin governance is invalid JSON"]
    if payload.get("programmeControlId") != "WLVOI-2026-09-01-ownership-001":
        errors.append("WLVOI Medical Core-repin control differs")
    if payload.get("recordId") != "POST-PH12-WLVOI-MEDICAL-CORE-REPIN-001":
        errors.append("WLVOI Medical Core-repin record differs")
    if payload.get("entryBase") != {"commit": BASE_COMMIT, "tree": BASE_TREE}:
        errors.append("WLVOI Medical Core-repin base differs")
    resolved = payload.get("resolvedCoreDependency", {})
    expected = {
        "repository": "Raster-Lab/VoxeliaCore",
        "url": CORE_URL,
        "commit": CORE_COMMIT,
        "tree": CORE_TREE,
        "requirement": "exact_revision",
        "packageResolvedOriginHash": ORIGIN_HASH,
    }
    if resolved != expected:
        errors.append("WLVOI Medical Core-repin dependency record differs")
    scope = payload.get("scope", {})
    for key in (
        "dependencyPinOnly",
        "medicalProductionSourceChanged",
        "medicalTestsChanged",
        "presetIdentityOrPolicyChanged",
        "historicalGovernanceOrCheckerChanged",
        "sourcePaddingOwnershipAdded",
    ):
        expected_value = key == "dependencyPinOnly"
        if scope.get(key) is not expected_value:
            errors.append(f"WLVOI Medical Core-repin scope differs: {key}")
    for key in ("acceptanceClaim", "releaseClaim", "clinicalClaim", "patientUseClaim"):
        if payload.get(key) is not False:
            errors.append(f"WLVOI Medical Core-repin claim differs: {key}")
    return errors


def base_errors(root: Path = ROOT) -> list[str]:
    errors: list[str] = []
    tree = command(root, "git", "show", "-s", "--format=%T", BASE_COMMIT)
    if tree.returncode or tree.stdout.decode().strip() != BASE_TREE:
        errors.append("WLVOI Medical Core-repin predecessor differs")
    if command(root, "git", "merge-base", "--is-ancestor", BASE_COMMIT, "HEAD").returncode:
        errors.append("WLVOI Medical Core-repin predecessor is not retained")
    return errors


def package_errors(root: Path = ROOT) -> list[str]:
    errors: list[str] = []
    package = (root / "Package.swift").read_text(encoding="utf-8")
    if package.count(CORE_URL) != 1 or package.count(CORE_COMMIT) != 1:
        errors.append("WLVOI Medical Core-repin Package.swift differs")
    if PREDECESSOR_CORE_COMMIT in package or package.count(".package(") != 1:
        errors.append("WLVOI Medical Core-repin manifest topology differs")
    resolved = load_json("Package.resolved", root)
    expected_pin = {
        "identity": "voxeliacore",
        "kind": "remoteSourceControl",
        "location": CORE_URL,
        "state": {"revision": CORE_COMMIT},
    }
    if resolved.get("originHash") != ORIGIN_HASH or resolved.get("pins") != [expected_pin]:
        errors.append("WLVOI Medical Core-repin Package.resolved differs")
    notice = (root / "THIRD_PARTY_NOTICES.md").read_text(encoding="utf-8")
    if notice.count(CORE_COMMIT) != 1 or PREDECESSOR_CORE_COMMIT in notice:
        errors.append("WLVOI Medical Core-repin notice differs")
    return errors


def effective_inventory(root: Path = ROOT) -> tuple[set[tuple[str, str]], list[str]]:
    statuses: dict[str, str] = {}
    errors: list[str] = []

    def record(status: str, path: str) -> None:
        normalized = status[0]
        if normalized not in {"A", "M"}:
            errors.append(f"WLVOI Medical Core-repin inventory status differs: {path}")
            return
        prior = statuses.get(path)
        statuses[path] = "A" if prior == "A" or normalized == "A" else "M"

    for arguments in (
        ("git", "diff", "--name-status", BASE_COMMIT, "HEAD"),
        ("git", "diff", "--cached", "--name-status"),
        ("git", "diff", "--name-status"),
    ):
        result = command(root, *arguments)
        if result.returncode:
            errors.append("WLVOI Medical Core-repin inventory unavailable")
            continue
        for line in result.stdout.decode().splitlines():
            fields = line.split("\t")
            if len(fields) >= 2:
                record(fields[0], fields[-1])
    untracked = command(root, "git", "ls-files", "--others", "--exclude-standard")
    if untracked.returncode:
        errors.append("WLVOI Medical Core-repin untracked inventory unavailable")
    else:
        for relative in untracked.stdout.decode().splitlines():
            record("A", relative)
    return {(status, path) for path, status in statuses.items()}, errors


def inventory_errors(root: Path = ROOT) -> list[str]:
    observed, errors = effective_inventory(root)
    missing = sorted(EXPECTED_INVENTORY - observed)
    unexpected = sorted(observed - EXPECTED_INVENTORY)
    if missing:
        errors.append(f"WLVOI Medical Core-repin inventory missing: {missing}")
    if unexpected:
        errors.append(f"WLVOI Medical Core-repin inventory unexpected: {unexpected}")
    return errors


def script_errors(root: Path = ROOT) -> list[str]:
    source = (root / "Scripts/conformance.sh").read_text(encoding="utf-8")
    required = (
        "check_wlvoi_medical_core_repin.py",
        "test_check_wlvoi_medical_core_repin.py",
        "WLVOI-04A",
    )
    return [f"WLVOI Medical Core-repin script token missing: {token}" for token in required if token not in source]


def replay_predecessor(root: Path = ROOT) -> list[str]:
    with tempfile.TemporaryDirectory(prefix="voxelia-medical-core-repin-") as directory:
        clone = Path(directory) / "repository"
        cloned = command(
            Path(directory),
            "git", "clone", "--quiet", "--no-local", "--no-checkout", str(root), str(clone),
        )
        if cloned.returncode:
            return ["WLVOI Medical predecessor clone failed"]
        if command(clone, "git", "checkout", "--quiet", "--detach", BASE_COMMIT).returncode:
            return ["WLVOI Medical predecessor checkout failed"]
        checked = command(clone, "python3", "Scripts/check_wlvoi_medical.py", "conformance")
        if checked.returncode:
            return ["WLVOI Medical predecessor conformance replay failed"]
    return []


def all_errors(root: Path = ROOT, include_replay: bool = False) -> list[str]:
    errors = [
        *governance_errors(root),
        *base_errors(root),
        *package_errors(root),
        *inventory_errors(root),
        *script_errors(root),
    ]
    if include_replay:
        errors.extend(replay_predecessor(root))
    return errors


def main() -> int:
    mode = sys.argv[1] if len(sys.argv) > 1 else "lint"
    if mode not in {"lint", "conformance"}:
        print("error: expected lint or conformance", file=sys.stderr)
        return 2
    errors = all_errors(include_replay=mode == "conformance")
    for error in errors:
        print(f"error: {error}", file=sys.stderr)
    if errors:
        return 1
    print(f"WLVOI-04A Medical Core repin {mode} passed")
    return 0


if __name__ == "__main__":
    raise SystemExit(main())
