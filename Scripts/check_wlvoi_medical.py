#!/usr/bin/env python3
# SPDX-License-Identifier: MIT
"""Fail-closed checks for the WLVOI-04 Medical successor."""

from __future__ import annotations

import hashlib
import json
import re
import subprocess
import sys
import tempfile
from pathlib import Path
from typing import Any


ROOT = Path(__file__).resolve().parent.parent
BASE_COMMIT = "58d0809bb12d5120b9fbc8eb4684bf5a5f22628a"
BASE_TREE = "166a903ac3fa6784e3e50e6aa867d6703ae933dd"
CORE_COMMIT = "1caeaef93dc637aa6727004b1c67df9da9661ddb"
CORE_TREE = "25e0e1aa422d680ef2148b99154bcd3f242ab3de"
CORE_URL = "https://github.com/Raster-Lab/VoxeliaCore.git"
PACKAGE_ORIGIN_HASH = "00258704ed76141c586e00cb660763281e8d89e81e84faf731fb02d6a08aa987"
CONTROL_ID = "WLVOI-2026-09-01-ownership-001"
RECORD_ID = "POST-PH12-WLVOI-MEDICAL-001"
ARCHITECTURE_SHA256 = "643ae389ea0541b12cf5a6eadea58b233fe7d8e6bf47ccfd051a511cc1df7511"
ENTRY_CHECKER_SHA256 = (
    "6ec163efad3d4537d0db4e6c0a704aceae2e105906abb4f51a3cebc68d6d40f5"
)
HISTORICAL_D92_COMMIT = "3764790c05121c9a40138cd5e637f1b9eb6bb449"
HISTORICAL_D92_TREE = "80857e387d8e34b5e4806beeb7739e37eb27fd7a"
HISTORICAL_D92_CHECKER_SHA256 = (
    "7252a658ec18e3e5c348fb6d2cc1c3218fb846bf5a3fc2115eb510f25b072294"
)
DOMAIN_OPAQUE_DOMAIN = "voxelia.scalar-domain.standard.v1"
DOMAIN_SEED = "voxelia.standard.scalar-domain.ct-hounsfield.v1"
UNIT_OPAQUE_DOMAIN = "voxelia.scalar-unit.standard.v1"
UNIT_SEED = "voxelia.standard.scalar-unit.ucum-hounsfield.v1"

GOVERNANCE_FILES = {
    "Governance/POST_PH12_WLVOI_MEDICAL_API_OWNERSHIP.json": (
        "8f6e7cca2bda185f5230873ea34a6a79e1718e405d45c07b0eec56ff8bbaf2db"
    ),
    "Governance/POST_PH12_WLVOI_MEDICAL_DEPENDENCY_ALLOWLIST.json": (
        "e99213f9c5978330f3cb370de68b4543af1dc8c70f9429a7a59f14ba28f93e8c"
    ),
    "Governance/POST_PH12_WLVOI_MEDICAL_GOVERNANCE.json": (
        "f0e429fa87ee12a1eaacef3011d4f2912ad6be69f9d242a4ce88198092eb446b"
    ),
    "Governance/POST_PH12_WLVOI_MEDICAL_REFUSAL_REGISTRY.json": (
        "b003929d28fbe6ed6fd62922692ce179e6434ce87505e5f3d65f6845aea2ef6d"
    ),
    "Governance/POST_PH12_WLVOI_MEDICAL_REQUIREMENTS.json": (
        "0835d2c2ffe1a2ef67b29d8cd58f3cfe771faeff6c527741d4394cc374fc0885"
    ),
    "Governance/POST_PH12_WLVOI_MEDICAL_TRACEABILITY.json": (
        "49a6deeaa1814745f391e3bed88249ae4ffb9510edfaafd903b853eb32f3a785"
    ),
}

SOURCE_FILES = {
    "Sources/VoxeliaMedical/MedicalPresentationCompatibility.swift",
    "Sources/VoxeliaMedical/MedicalPresentationIdentity.swift",
    "Sources/VoxeliaMedical/MedicalPresentationPresets.swift",
}
TEST_FILE = "Tests/VoxeliaMedicalTests/WLVOI04MedicalPresentationTests.swift"
PROTECTED_HISTORICAL_FILES = {
    "Docs/CONTROLLED_INPUT.json",
    "Governance/API_OWNERSHIP.json",
    "Governance/DEPENDENCY_ALLOWLIST.json",
    "Governance/REQUIREMENTS.json",
    "Governance/REUSE_LEDGER.json",
    "Scripts/check_conformance.py",
    "Scripts/medical_boundary.py",
    "Tests/VoxeliaMedicalTests/MedicalSemanticTests.swift",
    *(f"Docs/ADR/{number:04d}-" for number in []),
}
EXPECTED_INVENTORY = {
    ("M", "AGENTS.md"),
    ("M", "Docs/ARCHITECTURE.md"),
    ("A", "Docs/ADR/0009-wlvoi-medical-presentation-ownership.md"),
    *(('A', path) for path in GOVERNANCE_FILES),
    ("M", "Package.resolved"),
    ("M", "Package.swift"),
    ("M", "README.md"),
    ("M", "Scripts/conformance.sh"),
    ("A", "Scripts/check_wlvoi_medical.py"),
    ("A", "Scripts/Tests/test_check_wlvoi_medical.py"),
    ("M", "Sources/VoxeliaMedical/MedicalBoneWindowLevel.swift"),
    ("M", "Sources/VoxeliaMedical/MedicalPresets.swift"),
    *(('A', path) for path in SOURCE_FILES),
    ("A", TEST_FILE),
    ("M", "THIRD_PARTY_NOTICES.md"),
}
REQUIREMENTS = {f"REQ-MED-WLVOI-{number:03d}" for number in range(1, 8)}
TESTS = {
    *(f"WLVOI-MED-T{number:03d}" for number in range(1, 11)),
    "WLVOI-MED-CONFORMANCE",
    "WLVOI-MED-HISTORICAL",
}
STATUSES = [
    "compatible",
    "compatibleWithConstraints",
    "unsupportedValueDomain",
    "insufficientMetadata",
    "unavailableCalibration",
]
REFUSALS = [
    ("VOX-MEDP-001", "operational", "MedicalPresentationContractError", "invalidPresetVersion"),
    ("VOX-MEDP-002", "operational", "MedicalPresentationContractError", "invalidText"),
    ("VOX-MEDP-003", "safety", "MedicalPresentationContractError", "invalidDisplayProbe"),
    ("VOX-MEDP-004", "operational", "MedicalPresentationContractError", "duplicateApplicabilityConstraint"),
    ("VOX-MEDP-005", "safety", "MedicalPresentationContractError", "incompatiblePresentationComponents"),
    ("VOX-MEDP-006", "safety", "MedicalPresentationContractError", "missingResolvedMaterial"),
]
PUBLIC_TYPES = {
    "MedicalPresetVersion",
    "MedicalPresentationTextField",
    "MedicalPresentationContractError",
    "MedicalPresentationRefusalRegistry",
    "MedicalPresetProvenance",
    "MedicalPresentationContentIdentity",
    "MedicalScalarValueIdentityLibrary",
    "MedicalPresetValueRequirement",
    "MedicalCalibrationAvailability",
    "MedicalDisplayContext",
    "MedicalPresetApplicabilityConstraint",
    "MedicalPresetCompatibilityStatus",
    "MedicalPresetCompatibilityReasonCode",
    "MedicalPresetCompatibilityReason",
    "MedicalPresetCompatibilityResult",
    "MedicalDisplayProbe",
    "MedicalDisplayValidationProfile",
    "MedicalDisplayPreset",
    "MedicalVolumeMaterialPreset",
    "MedicalPresentationPreset",
    "MedicalPresetResolution",
    "MedicalPresentationPresetCatalog",
    "MedicalPresentationPresetLibrary",
}


def command(root: Path, *arguments: str) -> subprocess.CompletedProcess[bytes]:
    return subprocess.run(arguments, cwd=root, capture_output=True, check=False)


def sha256(data: bytes) -> str:
    return hashlib.sha256(data).hexdigest()


def load_json(relative: str, root: Path = ROOT) -> Any:
    return json.loads((root / relative).read_text(encoding="utf-8"))


def revision_bytes(root: Path, revision: str, relative: str) -> bytes | None:
    result = command(root, "git", "show", f"{revision}:{relative}")
    return None if result.returncode else result.stdout


def governance_errors(root: Path = ROOT) -> list[str]:
    errors: list[str] = []
    for relative, expected_hash in GOVERNANCE_FILES.items():
        path = root / relative
        if not path.is_file():
            errors.append(f"WLVOI Medical governance is missing: {relative}")
            continue
        if sha256(path.read_bytes()) != expected_hash:
            errors.append(f"WLVOI Medical governance differs: {relative}")
            continue
        try:
            payload = load_json(relative, root)
        except json.JSONDecodeError:
            errors.append(f"WLVOI Medical governance is invalid JSON: {relative}")
            continue
        if payload.get("programmeControlId") != CONTROL_ID:
            errors.append(f"WLVOI Medical control identifier differs: {relative}")
        if payload.get("recordId") != RECORD_ID:
            errors.append(f"WLVOI Medical record identifier differs: {relative}")
        for claim in ("acceptanceClaim", "releaseClaim"):
            if payload.get(claim) is not False:
                errors.append(f"WLVOI Medical {claim} differs: {relative}")

    governance = load_json("Governance/POST_PH12_WLVOI_MEDICAL_GOVERNANCE.json", root)
    if governance.get("entryBase") != {"commit": BASE_COMMIT, "tree": BASE_TREE}:
        errors.append("WLVOI Medical entry base differs")
    if governance.get("architecture", {}).get("adoptedSha256") != ARCHITECTURE_SHA256:
        errors.append("WLVOI Medical architecture digest differs")
    core = governance.get("coreDependency", {})
    if core.get("commit") != CORE_COMMIT or core.get("tree") != CORE_TREE:
        errors.append("WLVOI Medical Core candidate differs")
    identity = governance.get("sharedScalarValueIdentityContract", {})
    expected_identity = {
        "computedTomographyHounsfieldDomainOpaqueDomain": DOMAIN_OPAQUE_DOMAIN,
        "computedTomographyHounsfieldDomainSeed": DOMAIN_SEED,
        "hounsfieldUnitOpaqueDomain": UNIT_OPAQUE_DOMAIN,
        "hounsfieldUnitSeed": UNIT_SEED,
    }
    for key, value in expected_identity.items():
        if identity.get(key) != value:
            errors.append(f"WLVOI Medical shared identity differs: {key}")
    historical = governance.get("historicalClosure", {})
    if historical.get("historicalD92Commit") != HISTORICAL_D92_COMMIT:
        errors.append("WLVOI Medical historical D92 commit differs")
    if historical.get("historicalD92Tree") != HISTORICAL_D92_TREE:
        errors.append("WLVOI Medical historical D92 tree differs")
    if historical.get("historicalD92ConformanceCheckerSha256") != HISTORICAL_D92_CHECKER_SHA256:
        errors.append("WLVOI Medical historical D92 checker digest differs")
    qualification = governance.get("currentMainQualification", {})
    if qualification.get("commit") != BASE_COMMIT or qualification.get("tree") != BASE_TREE:
        errors.append("WLVOI Medical current-main qualification differs")
    if qualification.get("entryConformanceCheckerSha256") != ENTRY_CHECKER_SHA256:
        errors.append("WLVOI Medical entry checker qualification differs")
    if qualification.get("inheritedCheckerFinding") != "CONF-MED-D92-DECISION":
        errors.append("WLVOI Medical inherited checker finding differs")
    if qualification.get("productionContractFailure") is not False:
        errors.append("WLVOI Medical inherited checker finding is overstated")

    requirements = load_json(
        "Governance/POST_PH12_WLVOI_MEDICAL_REQUIREMENTS.json", root
    ).get("requirements", [])
    traceability = load_json(
        "Governance/POST_PH12_WLVOI_MEDICAL_TRACEABILITY.json", root
    ).get("tests", [])
    requirement_ids = [str(row.get("id", "")) for row in requirements]
    test_ids = [str(row.get("id", "")) for row in traceability]
    if set(requirement_ids) != REQUIREMENTS or len(requirement_ids) != len(REQUIREMENTS):
        errors.append("WLVOI Medical requirements differ or duplicate")
    if set(test_ids) != TESTS or len(test_ids) != len(TESTS):
        errors.append("WLVOI Medical traceability differs or duplicates")
    traced: dict[str, set[str]] = {identifier: set() for identifier in REQUIREMENTS}
    for row in traceability:
        for requirement in row.get("requirements", []):
            if requirement not in traced:
                errors.append(f"WLVOI Medical traceability has unknown requirement: {requirement}")
            else:
                traced[requirement].add(str(row.get("id", "")))
    for row in requirements:
        identifier = str(row.get("id", ""))
        if identifier in traced and set(row.get("verification", [])) != traced[identifier]:
            errors.append(f"WLVOI Medical verification differs: {identifier}")
    if any(not witnesses for witnesses in traced.values()):
        errors.append("WLVOI Medical requirements are not fully covered")

    refusals = load_json(
        "Governance/POST_PH12_WLVOI_MEDICAL_REFUSAL_REGISTRY.json", root
    ).get("entries", [])
    observed_refusals = [
        (row.get("code"), row.get("severity"), row.get("type"), row.get("case"))
        for row in refusals
    ]
    if observed_refusals != REFUSALS:
        errors.append("WLVOI Medical refusal registry differs")

    ownership = load_json(
        "Governance/POST_PH12_WLVOI_MEDICAL_API_OWNERSHIP.json", root
    )
    owned = {
        public_type
        for row in ownership.get("owners", [])
        for public_type in row.get("publicTypes", [])
    }
    if owned != PUBLIC_TYPES:
        errors.append("WLVOI Medical public API ownership differs")
    return errors


def base_and_history_errors(root: Path = ROOT) -> list[str]:
    errors: list[str] = []
    observed = command(root, "git", "rev-parse", f"{BASE_COMMIT}^{{tree}}")
    if observed.returncode or observed.stdout.decode().strip() != BASE_TREE:
        errors.append("WLVOI Medical base commit/tree differs")
    if command(root, "git", "merge-base", "--is-ancestor", BASE_COMMIT, "HEAD").returncode:
        errors.append("WLVOI Medical HEAD does not retain the entry base")
    for relative in PROTECTED_HISTORICAL_FILES:
        historical = revision_bytes(root, BASE_COMMIT, relative)
        current = root / relative
        if historical is None or not current.is_file() or current.read_bytes() != historical:
            errors.append(f"WLVOI Medical historical record differs: {relative}")
    checker = root / "Scripts/check_conformance.py"
    if not checker.is_file() or sha256(checker.read_bytes()) != ENTRY_CHECKER_SHA256:
        errors.append("WLVOI Medical historical checker differs")
    for number in range(1, 9):
        matches = sorted((root / "Docs/ADR").glob(f"{number:04d}-*.md"))
        if len(matches) != 1:
            errors.append(f"WLVOI Medical historical ADR inventory differs: {number:04d}")
            continue
        relative = matches[0].relative_to(root).as_posix()
        historical = revision_bytes(root, BASE_COMMIT, relative)
        if historical is None or matches[0].read_bytes() != historical:
            errors.append(f"WLVOI Medical historical ADR differs: {relative}")
    return errors


def package_errors(root: Path = ROOT) -> list[str]:
    errors: list[str] = []
    package = (root / "Package.swift").read_text(encoding="utf-8")
    if package.count(CORE_URL) != 1 or package.count(CORE_COMMIT) != 1:
        errors.append("WLVOI Medical Package.swift Core pin differs")
    if ".package(" not in package or package.count(".package(") != 1:
        errors.append("WLVOI Medical package dependency count differs")
    resolved = load_json("Package.resolved", root)
    pins = resolved.get("pins", [])
    if resolved.get("originHash") != PACKAGE_ORIGIN_HASH or len(pins) != 1:
        errors.append("WLVOI Medical Package.resolved topology differs")
    elif pins[0] != {
        "identity": "voxeliacore",
        "kind": "remoteSourceControl",
        "location": CORE_URL,
        "state": {"revision": CORE_COMMIT},
    }:
        errors.append("WLVOI Medical Package.resolved Core pin differs")
    allowlist = load_json(
        "Governance/POST_PH12_WLVOI_MEDICAL_DEPENDENCY_ALLOWLIST.json", root
    )
    row = allowlist.get("packageDependencies", [{}])[0]
    if row.get("resolvedRevision") != CORE_COMMIT or row.get("resolvedTree") != CORE_TREE:
        errors.append("WLVOI Medical successor allowlist differs")
    notice = (root / "THIRD_PARTY_NOTICES.md").read_text(encoding="utf-8")
    if notice.count(CORE_COMMIT) != 1 or "a9e8248ddf88110da70a59d08558c221bcd4a9ce" in notice:
        errors.append("WLVOI Medical third-party notice differs")
    return errors


def source_contract_errors(sources: dict[str, str]) -> list[str]:
    errors: list[str] = []
    if set(sources) != SOURCE_FILES:
        errors.append("WLVOI Medical production source set differs")
        return errors
    forbidden = re.compile(
        r"\b(?:DICOM|Brain|SwiftUI|UIKit|AppKit|PACS|OneRender|OneRenderV2|VTK)\b",
        re.IGNORECASE,
    )
    allowed_imports = {"Foundation", "VoxeliaCore", "VoxeliaRendering"}
    for relative, source in sources.items():
        if not source.startswith("// SPDX-License-Identifier: MIT\n"):
            errors.append(f"WLVOI Medical source lacks MIT SPDX: {relative}")
        match = forbidden.search(source)
        if match:
            errors.append(f"WLVOI Medical forbidden source token is present: {match.group(0)}")
        imports = set(re.findall(r"^import ([A-Za-z0-9_]+)$", source, re.MULTILINE))
        if not imports <= allowed_imports:
            errors.append(f"WLVOI Medical source import differs: {relative}")

    combined = "\n".join(sources.values())
    required_tokens = (
        "public struct MedicalDisplayPreset",
        "public struct MedicalVolumeMaterialPreset",
        "public struct MedicalPresentationPreset",
        "public struct MedicalPresetResolution",
        "public enum MedicalPresentationPresetLibrary",
        "public enum MedicalPresetCompatibilityStatus",
        "public enum MedicalScalarValueIdentityLibrary",
        DOMAIN_OPAQUE_DOMAIN,
        DOMAIN_SEED,
        UNIT_OPAQUE_DOMAIN,
        UNIT_SEED,
        "materialMapping: try material?.coreMapping()",
        "classification: .catalogueDefined",
        "guard compatibility.isResolvable else",
        "Source-specific provenance",
        "centre: MedicalBoneWindowLevel.defaultLevel",
        "width: MedicalBoneWindowLevel.defaultWidth",
    )
    for token in required_tokens:
        if token not in combined:
            errors.append(f"WLVOI Medical source token is missing: {token}")
    status_source = sources["Sources/VoxeliaMedical/MedicalPresentationCompatibility.swift"]
    observed_statuses = re.findall(
        r"^  case ([A-Za-z][A-Za-z0-9]*)$",
        status_source[status_source.find("public enum MedicalPresetCompatibilityStatus"):
                      status_source.find("public enum MedicalPresetCompatibilityReasonCode")],
        re.MULTILINE,
    )
    if observed_statuses != STATUSES:
        errors.append("WLVOI Medical compatibility status cases differ")
    declared = set(
        re.findall(
            r"public (?:struct|enum) ([A-Za-z][A-Za-z0-9]*)",
            combined,
        )
    )
    if declared != PUBLIC_TYPES:
        errors.append("WLVOI Medical public type declarations differ from ownership")
    return errors


def source_errors(root: Path = ROOT) -> list[str]:
    sources: dict[str, str] = {}
    for relative in SOURCE_FILES:
        path = root / relative
        if path.is_file():
            sources[relative] = path.read_text(encoding="utf-8")
    return source_contract_errors(sources)


def witness_errors(root: Path = ROOT) -> list[str]:
    errors: list[str] = []
    path = root / TEST_FILE
    if not path.is_file():
        return ["WLVOI Medical witness is missing"]
    source = path.read_text(encoding="utf-8")
    if not source.startswith("// SPDX-License-Identifier: MIT\n"):
        errors.append("WLVOI Medical witness lacks MIT SPDX")
    required = (
        "testCuratedCatalogPublishesOnlyVersionedLungSoftTissueAndBone",
        "testCuratedDisplayWindowsAndAnalyticalProfilesAreExact",
        "testOptionalMaterialsPreserveEveryLegacyControlPointAtDefaultWindow",
        "testCompatibilityReturnsAllFiveStatusesWithDeterministicReasons",
        "testConfirmedConstraintBecomesCompatible",
        "testResolutionProducesGenericCoreMappingOnlyWhenCompatible",
        "testDomainAndUnitRequirementsIgnoreSourceSpecificProvenance",
        "testBoneGuidanceResolvesSeparateDisplayAndMaterialWithoutCoreClamping",
        "testContentIdentityIsDeterministicAndDefinitionSensitive",
        "testPresentationDefinitionRefusalsAreStableAndFailClosed",
    )
    for token in required:
        if source.count(token) != 1:
            errors.append(f"WLVOI Medical witness token differs: {token}")
    legacy = root / "Tests/VoxeliaMedicalTests/MedicalSemanticTests.swift"
    historical = revision_bytes(root, BASE_COMMIT, legacy.relative_to(root).as_posix())
    if historical is None or legacy.read_bytes() != historical:
        errors.append("WLVOI Medical legacy witness differs")
    return errors


def effective_inventory(root: Path) -> tuple[set[tuple[str, str]], list[str]]:
    statuses: dict[str, str] = {}
    errors: list[str] = []

    def record(status: str, path: str) -> None:
        normalized = status[0]
        if normalized in {"D", "R", "C"}:
            errors.append(f"WLVOI Medical inventory deletes, renames or copies: {path}")
            return
        previous = statuses.get(path)
        if previous is None or previous == normalized:
            statuses[path] = normalized
        elif {previous, normalized} == {"A", "M"}:
            statuses[path] = "A"
        else:
            errors.append(f"WLVOI Medical inventory status conflicts: {path}")

    for arguments in (
        ("git", "diff", "--name-status", BASE_COMMIT, "HEAD"),
        ("git", "diff", "--cached", "--name-status"),
        ("git", "diff", "--name-status"),
    ):
        result = command(root, *arguments)
        if result.returncode:
            errors.append("WLVOI Medical inventory is unavailable")
            continue
        for line in result.stdout.decode().splitlines():
            fields = line.split("\t")
            if len(fields) >= 2:
                record(fields[0], fields[-1])
    untracked = command(root, "git", "ls-files", "--others", "--exclude-standard")
    if untracked.returncode:
        errors.append("WLVOI Medical untracked inventory is unavailable")
    else:
        for path in untracked.stdout.decode().splitlines():
            record("A", path)
    return {(status, path) for path, status in statuses.items()}, errors


def inventory_errors(root: Path = ROOT) -> list[str]:
    observed, errors = effective_inventory(root)
    if observed != EXPECTED_INVENTORY:
        missing = sorted(EXPECTED_INVENTORY - observed)
        unexpected = sorted(observed - EXPECTED_INVENTORY)
        if missing:
            errors.append(f"WLVOI Medical inventory missing: {missing}")
        if unexpected:
            errors.append(f"WLVOI Medical inventory unexpected: {unexpected}")
    return errors


def authority_and_script_errors(root: Path = ROOT) -> list[str]:
    errors: list[str] = []
    agents = (root / "AGENTS.md").read_text(encoding="utf-8")
    required_authority = (
        "## WLVOI-04 Medical presentation-ownership successor",
        CONTROL_ID,
        ARCHITECTURE_SHA256,
        BASE_COMMIT,
        BASE_TREE,
        CORE_COMMIT,
        CORE_TREE,
        "Soft Tissue, Bone and Lung",
        "centre 400 and width 1800",
        "`--no-local`",
        HISTORICAL_D92_COMMIT,
        "CONF-MED-D92-DECISION",
        "no main-merge,",
    )
    for token in required_authority:
        if token not in agents:
            errors.append(f"WLVOI Medical authority token is missing: {token}")
    conformance = (root / "Scripts/conformance.sh").read_text(encoding="utf-8")
    for token in (
        "check_wlvoi_medical.py",
        "test_check_wlvoi_medical.py",
        "exact historical D92 Medical replay",
    ):
        if token not in conformance:
            errors.append(f"WLVOI Medical conformance entry token is missing: {token}")
    if "check_conformance.py" in conformance:
        errors.append("WLVOI Medical live entrypoint still applies the historical checker")
    return errors


def historical_replay_errors(root: Path = ROOT) -> list[str]:
    with tempfile.TemporaryDirectory(prefix="voxelia-wlvoi-medical-replay-") as directory:
        replay = Path(directory) / "repository"
        clone = command(
            root,
            "git",
            "clone",
            "--quiet",
            "--no-local",
            "--no-checkout",
            str(root),
            str(replay),
        )
        if clone.returncode:
            return ["WLVOI Medical historical disposable clone failed"]
        checkout = command(
            replay,
            "git",
            "checkout",
            "--quiet",
            "--detach",
            HISTORICAL_D92_COMMIT,
        )
        if checkout.returncode:
            return ["WLVOI Medical historical exact checkout failed"]
        tree = command(replay, "git", "rev-parse", "HEAD^{tree}")
        if tree.returncode or tree.stdout.decode().strip() != HISTORICAL_D92_TREE:
            return ["WLVOI Medical historical replay tree differs"]
        checker = replay / "Scripts/check_conformance.py"
        if (
            not checker.is_file()
            or sha256(checker.read_bytes()) != HISTORICAL_D92_CHECKER_SHA256
        ):
            return ["WLVOI Medical historical replay checker differs"]
        output = Path(directory) / "historical-conformance.json"
        result = command(
            replay,
            "python3",
            "Scripts/check_conformance.py",
            "--output",
            str(output),
        )
        if result.returncode:
            detail = (result.stdout + result.stderr).decode("utf-8", errors="replace")[-3000:]
            if output.is_file():
                detail += "\n" + output.read_text(encoding="utf-8")[-6000:]
            return [f"WLVOI Medical exact historical replay failed:\n{detail}"]
        try:
            payload = json.loads(output.read_text(encoding="utf-8"))
        except (OSError, json.JSONDecodeError):
            return ["WLVOI Medical historical replay result is unavailable"]
        if payload.get("status") != "passed":
            return ["WLVOI Medical historical replay result did not pass"]
    return []


def all_errors(root: Path = ROOT, include_replay: bool = False) -> list[str]:
    errors: list[str] = []
    for check in (
        governance_errors,
        base_and_history_errors,
        package_errors,
        source_errors,
        witness_errors,
        inventory_errors,
        authority_and_script_errors,
    ):
        errors.extend(check(root))
    if include_replay:
        errors.extend(historical_replay_errors(root))
    return errors


def main() -> int:
    mode = sys.argv[1] if len(sys.argv) > 1 else "conformance"
    if mode not in {"lint", "conformance"}:
        print("usage: check_wlvoi_medical.py [lint|conformance]")
        return 2
    errors = all_errors(include_replay=mode == "conformance")
    if errors:
        for error in errors:
            print(f"error: {error}")
        return 1
    print(f"WLVOI-04 Medical successor {mode} passed")
    return 0


if __name__ == "__main__":
    raise SystemExit(main())
