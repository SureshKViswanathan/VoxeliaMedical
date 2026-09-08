#!/usr/bin/env python3
# SPDX-License-Identifier: MIT
"""Fail-closed checker for the WLVOI-FOLLOW-005 Brain display preset."""

from __future__ import annotations

import hashlib
import json
import subprocess
import sys
import tempfile
from pathlib import Path
from typing import Any


ROOT = Path(__file__).resolve().parent.parent
BASE_COMMIT = "5d6833efcd19f487a7b5c2c2a9af99f1b04556ad"
BASE_TREE = "e5fc76d5478da92d23cb1c8a861bfe356b043c21"
GOVERNANCE = "Governance/POST_PH12_WLVOI_MEDICAL_BRAIN_PRESET.json"
GOVERNANCE_SHA256 = "f0505df6071d533d0a33884df529f9d457fb8e4b382f3d49993bb12e3fd22460"
SOURCE = "Sources/VoxeliaMedical/MedicalPresentationPresets.swift"
TEST = "Tests/VoxeliaMedicalTests/WLVOI04MedicalPresentationTests.swift"
# Repinned to VoxeliaCore 6ffe80d4 (current-frame contour reconstruction).
# The sole production dependency is allowed to move
# from the base-commit snapshot to exactly this accepted Core revision; the
# freeze is replaced by an exact-pin check (core_pin_errors), not removed.
CORE_URL = "https://github.com/Raster-Lab/VoxeliaCore.git"
CORE_COMMIT = "6ffe80d4441744770f9b2b00bf285f953fef278d"
EXPECTED_INVENTORY = {
    ("A", "Governance/POST_PH12_MEDICAL_CONTOUR_RECONSTRUCTION_REPIN.json"),
    ("A", "Governance/POST_PH12_MEDICAL_BONE_GRADIENT_FIELD.json"),
    ("A", "Governance/POST_PH12_MEDICAL_INTERIOR_GRADIENT_REPIN.json"),
    ("A", "Governance/POST_PH12_MEDICAL_DISPLAY_QUANTIZATION_REPIN.json"),
    ("M", "AGENTS.md"),
    ("A", GOVERNANCE),
    # Repinned to VoxeliaCore 32100515 (immutable-storage adoption successor):
    # the dependency manifests legitimately differ
    # from the Brain-preset base commit and are pinned by core_pin_errors.
    ("M", "Package.resolved"),
    ("M", "Package.swift"),
    ("M", "README.md"),
    ("M", "Scripts/conformance.sh"),
    ("A", "Scripts/check_wlvoi_medical_brain_preset.py"),
    ("A", "Scripts/Tests/test_check_wlvoi_medical_brain_preset.py"),
    ("M", SOURCE),
    ("M", TEST),
    # Surface-shading confidence successor (AGENTS.md, 2026-09-04): Medical
    # owns the CT headlight confidence values consumed through the repinned
    # Core gradient-confidence headlight contract.
    ("A", "Governance/POST_PH12_MEDICAL_SURFACE_SHADING_CONFIDENCE.json"),
    # Presentation-field successor (AGENTS.md, 2026-09-06): Medical owns the
    # CT target voxel size the Core box reduction is derived from.
    ("A", "Sources/VoxeliaMedical/MedicalPresentationField.swift"),
    ("A", "Governance/POST_PH12_MEDICAL_PRESENTATION_FIELD.json"),
    # Support-exclusion successor (AGENTS.md, 2026-09-07): Medical owns the CT
    # body and cortical thresholds the Core support exclusion is derived from.
    ("A", "Sources/VoxeliaMedical/MedicalPresentationSupportExclusion.swift"),
    ("A", "Governance/POST_PH12_MEDICAL_PRESENTATION_SUPPORT_EXCLUSION.json"),
    # Bone opacity-onset successor (AGENTS.md, 2026-09-07): the Bone material
    # revision 1.1.0 begins opacity at +200 HU; the Brain preset is untouched.
    ("M", "Sources/VoxeliaMedical/MedicalPresets.swift"),
    ("A", "Governance/POST_PH12_MEDICAL_BONE_OPACITY_ONSET.json"),
    ("A", "Tests/VoxeliaMedicalTests/MedicalBoneOpacityOnsetTests.swift"),
    ("A", "Governance/POST_PH12_MEDICAL_CURRENT_FRAME_REPIN.json"),
    ("A", "Governance/POST_PH12_MEDICAL_CURRENT_FRAME_COST_REPIN.json"),
    # Bone preview-only stencil successor: primary shading stays unchanged.
    ("A", "Governance/POST_PH12_MEDICAL_BONE_PREVIEW_SHADING.json"),
}


def command(root: Path, *arguments: str) -> subprocess.CompletedProcess[bytes]:
    return subprocess.run(arguments, cwd=root, capture_output=True, check=False)


def sha256(data: bytes) -> str:
    return hashlib.sha256(data).hexdigest()


def load_json(relative: str, root: Path = ROOT) -> Any:
    return json.loads((root / relative).read_text(encoding="utf-8"))


def governance_errors(root: Path = ROOT) -> list[str]:
    path = root / GOVERNANCE
    if not path.is_file():
        return ["Brain preset governance is missing"]
    if sha256(path.read_bytes()) != GOVERNANCE_SHA256:
        return ["Brain preset governance differs"]
    try:
        payload = load_json(GOVERNANCE, root)
    except json.JSONDecodeError:
        return ["Brain preset governance is invalid JSON"]
    errors: list[str] = []
    if payload.get("programmeControlId") != "WLVOI-2026-09-01-ownership-001":
        errors.append("Brain preset programme control differs")
    if payload.get("followOnItem") != "WLVOI-FOLLOW-005":
        errors.append("Brain preset follow-on identity differs")
    if payload.get("entryBase") != {"commit": BASE_COMMIT, "tree": BASE_TREE}:
        errors.append("Brain preset entry base differs")
    expected_preset = {
        "identifier": "preset.ct.brain",
        "version": "1.0.0",
        "displayName": "Brain",
        "modality": "computedTomography",
        "valueDomain": "calibratedHounsfield",
        "mapping": {
            "kind": "window",
            "centre": 40,
            "width": 80,
            "function": "linearExact",
        },
        "material": None,
        "author": "Raster Images India Private Ltd",
        "licenceIdentifier": "MIT",
    }
    if payload.get("preset") != expected_preset:
        errors.append("Brain preset governed definition differs")
    boundary = payload.get("boundary", {})
    for key in (
        "medicalOwnsNamedPolicy",
        "coreOwnsGenericMappingAndActiveState",
        "adapterParsesNoMedicalPreset",
        "applicationOwnsSelection",
    ):
        if boundary.get(key) is not True:
            errors.append(f"Brain preset ownership boundary differs: {key}")
    for key in ("sourcePixelsMutated", "volumeMaterialInferred"):
        if boundary.get(key) is not False:
            errors.append(f"Brain preset refusal boundary differs: {key}")
    for key in ("acceptanceClaim", "releaseClaim", "clinicalClaim", "patientUseClaim"):
        if payload.get(key) is not False:
            errors.append(f"Brain preset claim differs: {key}")
    return errors


def base_errors(root: Path = ROOT) -> list[str]:
    errors: list[str] = []
    tree = command(root, "git", "show", "-s", "--format=%T", BASE_COMMIT)
    if tree.returncode or tree.stdout.decode().strip() != BASE_TREE:
        errors.append("Brain preset predecessor differs")
    if command(root, "git", "merge-base", "--is-ancestor", BASE_COMMIT, "HEAD").returncode:
        errors.append("Brain preset predecessor is not retained")
    # Repinned to VoxeliaCore 32100515 (immutable-storage adoption successor):
    # Package.swift and Package.resolved are no longer
    # frozen at the Brain-preset base commit; core_pin_errors now pins them
    # fail-closed to the exact accepted Core revision instead.
    for relative in ("THIRD_PARTY_NOTICES.md",):
        if command(root, "git", "diff", "--quiet", BASE_COMMIT, "--", relative).returncode:
            errors.append(f"Brain preset protected dependency file differs: {relative}")
    return errors


def core_pin_errors(root: Path = ROOT) -> list[str]:
    # Repinned to VoxeliaCore 32100515 (immutable-storage adoption successor):
    # exact-pin replacement for the former base-commit
    # freeze on the dependency manifests.
    errors: list[str] = []
    package = (root / "Package.swift").read_text(encoding="utf-8")
    if package.count(CORE_URL) != 1 or package.count(CORE_COMMIT) != 1:
        errors.append("Brain preset Core pin differs: Package.swift")
    if package.count(".package(") != 1:
        errors.append("Brain preset manifest topology differs")
    resolved = load_json("Package.resolved", root)
    expected_pin = {
        "identity": "voxeliacore",
        "kind": "remoteSourceControl",
        "location": CORE_URL,
        "state": {"revision": CORE_COMMIT},
    }
    if resolved.get("pins") != [expected_pin]:
        errors.append("Brain preset Core pin differs: Package.resolved")
    return errors


def effective_inventory(root: Path = ROOT) -> tuple[set[tuple[str, str]], list[str]]:
    statuses: dict[str, str] = {}
    errors: list[str] = []

    def record(status: str, path: str) -> None:
        normalized = status[0]
        if normalized not in {"A", "M"}:
            errors.append(f"Brain preset inventory status differs: {path}")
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
            errors.append("Brain preset inventory unavailable")
            continue
        for line in result.stdout.decode().splitlines():
            fields = line.split("\t")
            if len(fields) >= 2:
                record(fields[0], fields[-1])
    untracked = command(root, "git", "ls-files", "--others", "--exclude-standard")
    if untracked.returncode:
        errors.append("Brain preset untracked inventory unavailable")
    else:
        for relative in untracked.stdout.decode().splitlines():
            record("A", relative)
    return {(status, path) for path, status in statuses.items()}, errors


def inventory_errors(root: Path = ROOT) -> list[str]:
    observed, errors = effective_inventory(root)
    missing = sorted(EXPECTED_INVENTORY - observed)
    unexpected = sorted(observed - EXPECTED_INVENTORY)
    if missing:
        errors.append(f"Brain preset inventory missing: {missing}")
    if unexpected:
        errors.append(f"Brain preset inventory unexpected: {unexpected}")
    return errors


def source_errors(root: Path = ROOT) -> list[str]:
    source = (root / SOURCE).read_text(encoding="utf-8")
    test = (root / TEST).read_text(encoding="utf-8")
    required_source = (
        'computedTomographyBrain() throws -> MedicalPresentationPreset',
        'MedicalSemanticIdentifier("preset.ct.brain")',
        'displayName: "Brain"',
        'let centre = 40.0',
        'let width = 80.0',
        'function: .linearExact',
        'material: nil',
        'modalityProfile: .computedTomographyHounsfield',
        'MedicalPresetValueRequirement.computedTomographyHounsfield',
        'author: "Raster Images India Private Ltd"',
        'licenceIdentifier: "MIT"',
    )
    required_test = (
        "testBrainIsAnExactDisplayPresetWithoutAnInferredVolumeMaterial",
        "XCTAssertNil(brain.material)",
        "XCTAssertNil(resolution.mapping?.materialMapping)",
        "(try MedicalPresentationPresetLibrary.computedTomographyBrain(), 40, 80)",
    )
    errors = [f"Brain preset source token missing: {token}" for token in required_source if token not in source]
    errors.extend(f"Brain preset test token missing: {token}" for token in required_test if token not in test)
    if "import DICOM" in source or "import OneRender" in source or "import VTK" in source:
        errors.append("Brain preset source crosses the Medical dependency boundary")
    if source.count('MedicalSemanticIdentifier("preset.ct.brain")') != 1:
        errors.append("Brain preset identity is not unique")
    return errors


def script_errors(root: Path = ROOT) -> list[str]:
    source = (root / "Scripts/conformance.sh").read_text(encoding="utf-8")
    required = (
        "check_wlvoi_medical_brain_preset.py",
        "test_check_wlvoi_medical_brain_preset.py",
        "WLVOI-FOLLOW-005",
    )
    return [f"Brain preset conformance token missing: {token}" for token in required if token not in source]


def replay_predecessor(root: Path = ROOT) -> list[str]:
    with tempfile.TemporaryDirectory(prefix="voxelia-medical-brain-predecessor-") as directory:
        clone = Path(directory) / "repository"
        cloned = command(
            Path(directory),
            "git", "clone", "--quiet", "--no-local", "--no-checkout", str(root), str(clone),
        )
        if cloned.returncode:
            return ["Brain preset predecessor clone failed"]
        if command(clone, "git", "checkout", "--quiet", "--detach", BASE_COMMIT).returncode:
            return ["Brain preset predecessor checkout failed"]
        checked = command(clone, "python3", "Scripts/check_wlvoi_medical_core_repin.py", "conformance")
        if checked.returncode:
            return ["Brain preset predecessor conformance replay failed"]
    return []


def all_errors(root: Path = ROOT, include_replay: bool = False) -> list[str]:
    errors = [
        *governance_errors(root),
        *base_errors(root),
        *core_pin_errors(root),
        *inventory_errors(root),
        *source_errors(root),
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
    print(f"WLVOI-FOLLOW-005 Medical Brain preset {mode} passed")
    return 0


if __name__ == "__main__":
    raise SystemExit(main())
