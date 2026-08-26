#!/usr/bin/env python3
"""Verify the accepted PH-00 VoxeliaMedical repository contract."""

from __future__ import annotations

import argparse
import hashlib
import json
import platform
import re
import subprocess
from pathlib import Path
from typing import Any


ROOT = Path(__file__).resolve().parent.parent
EXPECTED_LICENSE_SHA256 = (
    "744cf02040db2b51c4615804aceb0c8b812f8fc753369615a5d5c240f07bbdcf"
)
EXPECTED_BLUEPRINT_SHA256 = (
    "1d0629b57dadc372406b6b7b38d1abc03057006ee18df71099e2f198f7559c1c"
)
EXPECTED_ACCEPTANCE_SHA256 = (
    "22399329a81e7a6361db3b36c86ca05b862828cffdeb7fc57430a18f0f54c9ba"
)
EXPECTED_CORE_URL = "https://github.com/Raster-Lab/VoxeliaCore.git"
EXPECTED_CORE_VERSION = "0.1.0"
EXPECTED_CORE_REVISION = "b7f9488f965be3665910372505461bad9d0dcf81"


def load_json(relative_path: str) -> dict[str, Any]:
    with (ROOT / relative_path).open(encoding="utf-8") as handle:
        value = json.load(handle)
    if not isinstance(value, dict):
        raise ValueError(f"{relative_path} must contain a JSON object")
    return value


def record(
    checks: list[dict[str, object]],
    identifier: str,
    passed: bool,
    detail: str,
) -> None:
    checks.append(
        {
            "id": identifier,
            "status": "passed" if passed else "failed",
            "detail": detail,
        }
    )


def manifest_dump() -> dict[str, Any]:
    result = subprocess.run(
        ["swift", "package", "dump-package"],
        cwd=ROOT,
        check=True,
        capture_output=True,
        text=True,
    )
    value = json.loads(result.stdout)
    if not isinstance(value, dict):
        raise ValueError("SwiftPM manifest dump must be a JSON object")
    return value


def strict_memory_safety(target: dict[str, Any]) -> bool:
    settings = target.get("settings", [])
    return any(
        isinstance(setting, dict)
        and isinstance(setting.get("kind"), dict)
        and "strictMemorySafety" in setting["kind"]
        for setting in settings
    )


def dependency_requirement(manifest: dict[str, Any]) -> tuple[str, str, str]:
    dependencies = manifest.get("dependencies", [])
    if len(dependencies) != 1:
        return "", "", ""
    source_control = dependencies[0].get("sourceControl", [])
    if len(source_control) != 1:
        return "", "", ""
    dependency = source_control[0]
    remotes = dependency.get("location", {}).get("remote", [])
    url = remotes[0].get("urlString", "") if len(remotes) == 1 else ""
    requirement = dependency.get("requirement", {})
    if not isinstance(requirement, dict) or len(requirement) != 1:
        return str(url), "", ""
    kind, values = next(iter(requirement.items()))
    value = values[0] if isinstance(values, list) and len(values) == 1 else ""
    return str(url), str(kind), str(value)


def manifest_location_matches_declared_url(actual_url: str) -> bool:
    if actual_url == EXPECTED_CORE_URL:
        return True
    mirrors_path = ROOT / ".swiftpm" / "configuration" / "mirrors.json"
    if not mirrors_path.is_file():
        return False
    try:
        mirrors = json.loads(mirrors_path.read_text(encoding="utf-8"))
    except (OSError, json.JSONDecodeError):
        return False
    entries = mirrors.get("object", []) if isinstance(mirrors, dict) else []
    matches = [
        entry
        for entry in entries
        if isinstance(entry, dict) and entry.get("original") == EXPECTED_CORE_URL
    ]
    return len(matches) == 1 and matches[0].get("mirror") == actual_url


def main() -> int:
    parser = argparse.ArgumentParser()
    parser.add_argument(
        "--output",
        type=Path,
        default=ROOT / ".build" / "ph00" / "conformance-checks.json",
    )
    arguments = parser.parse_args()
    checks: list[dict[str, object]] = []

    try:
        manifest = manifest_dump()
        controlled = load_json("Docs/CONTROLLED_INPUT.json")
        requirements = load_json("Governance/REQUIREMENTS.json")
        ownership = load_json("Governance/API_OWNERSHIP.json")
        allowlist = load_json("Governance/DEPENDENCY_ALLOWLIST.json")
        resolved = load_json("Package.resolved")
    except (OSError, ValueError, json.JSONDecodeError, subprocess.CalledProcessError) as error:
        record(checks, "CONF-MED-INPUTS", False, type(error).__name__)
        manifest = {}
        controlled = {}
        requirements = {}
        ownership = {}
        allowlist = {}
        resolved = {}
    else:
        record(
            checks,
            "CONF-MED-INPUTS",
            True,
            "Manifest and governance inputs parsed.",
        )

    record(
        checks,
        "CONF-MED-TOOLS",
        manifest.get("toolsVersion", {}).get("_version") == "6.2.0",
        "Swift tools version is exactly 6.2.",
    )
    record(
        checks,
        "CONF-MED-LANGUAGE",
        manifest.get("swiftLanguageVersions") == ["6"],
        "Swift 6 is the only language mode.",
    )

    actual_platforms = {
        item.get("platformName"): item.get("version")
        for item in manifest.get("platforms", [])
        if isinstance(item, dict)
    }
    expected_platforms = {
        "macos": "15.0",
        "ios": "18.0",
        "tvos": "18.0",
        "visionos": "2.0",
    }
    record(
        checks,
        "CONF-MED-PLATFORMS",
        actual_platforms == expected_platforms,
        "Only the four accepted Apple platform baselines are declared.",
    )

    products = manifest.get("products", [])
    product_valid = (
        len(products) == 1
        and products[0].get("name") == "VoxeliaMedical"
        and products[0].get("targets") == ["VoxeliaMedical"]
        and "library" in products[0].get("type", {})
    )
    targets = manifest.get("targets", [])
    target_by_name = {
        item.get("name"): item for item in targets if isinstance(item, dict)
    }
    target_shape_valid = (
        set(target_by_name) == {"VoxeliaMedical", "VoxeliaMedicalTests"}
        and target_by_name.get("VoxeliaMedical", {}).get("type") == "regular"
        and target_by_name.get("VoxeliaMedicalTests", {}).get("type") == "test"
    )
    record(
        checks,
        "CONF-MED-MANIFEST",
        manifest.get("name") == "VoxeliaMedical"
        and product_valid
        and target_shape_valid,
        "Package, product and target topology matches PH-00.",
    )

    production_dependencies = target_by_name.get("VoxeliaMedical", {}).get(
        "dependencies",
        [],
    )
    test_dependencies = target_by_name.get("VoxeliaMedicalTests", {}).get(
        "dependencies",
        [],
    )
    expected_test_dependency = {"byName": ["VoxeliaMedical", None]}
    production_product = (
        production_dependencies[0].get("product", [])
        if len(production_dependencies) == 1
        and isinstance(production_dependencies[0], dict)
        else []
    )
    production_dependency_valid = (
        len(production_product) == 4
        and production_product[0] == "VoxeliaCore"
        and str(production_product[1]).lower() == "voxeliacore"
        and production_product[2:] == [None, None]
    )
    target_edges_valid = (
        production_dependency_valid
        and test_dependencies == [expected_test_dependency]
    )

    core_url, core_requirement_kind, core_requirement_value = (
        dependency_requirement(manifest)
    )
    allowlist_dependencies = allowlist.get("packageDependencies", [])
    allowlist_dependency = (
        allowlist_dependencies[0]
        if len(allowlist_dependencies) == 1
        and isinstance(allowlist_dependencies[0], dict)
        else {}
    )
    controlled_dependencies = controlled.get("upstreamProductionDependencies", [])
    controlled_dependency = (
        controlled_dependencies[0]
        if len(controlled_dependencies) == 1
        and isinstance(controlled_dependencies[0], dict)
        else {}
    )
    dependency_records_match = (
        manifest_location_matches_declared_url(core_url)
        and core_requirement_kind == "exact"
        and core_requirement_value == EXPECTED_CORE_VERSION
        and allowlist_dependency.get("identity") == "VoxeliaCore"
        and allowlist_dependency.get("url") == EXPECTED_CORE_URL
        and allowlist_dependency.get("requirement", {}).get("type") == "exact"
        and allowlist_dependency.get("requirement", {}).get("value")
        == EXPECTED_CORE_VERSION
        and allowlist_dependency.get("resolvedRevision")
        == EXPECTED_CORE_REVISION
        and controlled_dependency.get("repository") == "Raster-Lab/VoxeliaCore"
        and controlled_dependency.get("url") == EXPECTED_CORE_URL
        and controlled_dependency.get("requirement") == "exact"
        and controlled_dependency.get("version") == EXPECTED_CORE_VERSION
        and controlled_dependency.get("revision") == EXPECTED_CORE_REVISION
        and controlled_dependency.get("truthState") == "promotion_dependency_pin"
    )
    record(
        checks,
        "CONF-MED-DEPENDENCIES",
        target_edges_valid and dependency_records_match,
        "Only the matching exact Core promotion requirement and target edge exist.",
    )

    resolved_pins = resolved.get("pins", [])
    resolved_pin = (
        resolved_pins[0]
        if len(resolved_pins) == 1 and isinstance(resolved_pins[0], dict)
        else {}
    )
    resolved_state = resolved_pin.get("state", {})
    resolved_valid = (
        resolved.get("version") == 3
        and resolved_pin.get("identity") == "voxeliacore"
        and resolved_pin.get("kind") == "remoteSourceControl"
        and resolved_pin.get("location") == EXPECTED_CORE_URL
        and isinstance(resolved_state, dict)
        and set(resolved_state) == {"revision", "version"}
        and resolved_state.get("version") == EXPECTED_CORE_VERSION
        and resolved_state.get("revision") == EXPECTED_CORE_REVISION
    )
    record(
        checks,
        "CONF-MED-RESOLUTION",
        resolved_valid,
        "Package.resolved binds Core 0.1.0 to the reviewed promotion SHA.",
    )

    memory_safety_valid = (
        strict_memory_safety(target_by_name.get("VoxeliaMedical", {}))
        and strict_memory_safety(target_by_name.get("VoxeliaMedicalTests", {}))
    )
    record(
        checks,
        "CONF-MED-MEMORY-SAFETY",
        memory_safety_valid,
        "Strict memory-safety checking applies to both targets.",
    )

    source_paths = sorted(
        path.relative_to(ROOT).as_posix()
        for path in (ROOT / "Sources").rglob("*.swift")
    )
    test_paths = sorted(
        path.relative_to(ROOT).as_posix()
        for path in (ROOT / "Tests").rglob("*.swift")
    )
    marker_path = ROOT / "Sources/VoxeliaMedical/PH00CompileMarker.swift"
    marker = marker_path.read_text(encoding="utf-8") if marker_path.is_file() else ""
    marker_valid = (
        source_paths == ["Sources/VoxeliaMedical/PH00CompileMarker.swift"]
        and test_paths
        == ["Tests/VoxeliaMedicalTests/PH00CompileMarkerTests.swift"]
        and "// SPDX-License-Identifier: MIT" in marker
        and "#if !arch(arm64)" in marker
        and "os(macOS)" in marker
        and "os(iOS)" in marker
        and "os(tvOS)" in marker
        and "os(visionOS)" in marker
        and "enum PH00CompileMarker" in marker
        and not re.search(
            r"^\s*(?:public|open|package)\s+",
            marker,
            re.MULTILINE,
        )
    )
    record(
        checks,
        "CONF-MED-SOURCE",
        marker_valid,
        "Source and test trees remain the capability-free PH-00 marker scaffold.",
    )

    ownership_modules = ownership.get("modules", [])
    ownership_valid = (
        len(ownership_modules) == 1
        and ownership_modules[0].get("product") == "VoxeliaMedical"
        and ownership_modules[0].get("target") == "VoxeliaMedical"
        and ownership_modules[0].get("publicSymbols") == []
        and ownership_modules[0].get("publicCapability") == "none"
    )
    requirement_ids = {
        item.get("id")
        for item in requirements.get("requirements", [])
        if isinstance(item, dict)
    }
    requirements_valid = requirement_ids == {
        "REQ-MED-PH00-001",
        "REQ-MED-PH00-002",
        "REQ-MED-PH00-003",
        "REQ-MED-PH00-004",
        "REQ-MED-PH00-005",
        "REQ-MED-PH00-006",
    }
    record(
        checks,
        "CONF-MED-GOVERNANCE",
        ownership_valid and requirements_valid,
        "Requirement and API ownership registries are complete and conflict-free.",
    )

    blueprint = controlled.get("blueprint", {})
    acceptance = controlled.get("blueprintAcceptance", {})
    controlled_valid = (
        blueprint.get("documentId") == "VOXELIA-BP-4REPO-001"
        and blueprint.get("version") == "0.2.0"
        and blueprint.get("sha256") == EXPECTED_BLUEPRINT_SHA256
        and acceptance.get("decision") == "accepted"
        and acceptance.get("sha256") == EXPECTED_ACCEPTANCE_SHA256
        and controlled.get("phase") == "PH-00"
    )
    record(
        checks,
        "CONF-MED-CONTROLLED-INPUT",
        controlled_valid,
        "Accepted blueprint and acceptance record are bound by digest.",
    )

    agent_files = sorted(
        path.relative_to(ROOT).as_posix()
        for path in ROOT.rglob("AGENTS.md")
        if ".build" not in path.parts and ".git" not in path.parts
    )
    record(
        checks,
        "CONF-MED-INSTRUCTIONS",
        agent_files == ["AGENTS.md"],
        "One canonical root instruction file governs the repository.",
    )

    license_path = ROOT / "LICENSE"
    licence_digest = (
        hashlib.sha256(license_path.read_bytes()).hexdigest()
        if license_path.is_file()
        else ""
    )
    record(
        checks,
        "CONF-MED-LICENCE",
        licence_digest == EXPECTED_LICENSE_SHA256,
        "Inherited MIT licence bytes match the controlled digest.",
    )

    privacy_path = ROOT / "PRIVACY.md"
    privacy = (
        privacy_path.read_text(encoding="utf-8")
        if privacy_path.is_file()
        else ""
    )
    privacy_valid = (
        "masked" in privacy
        and "de-identified" in privacy
        and "DICOM PS3.15" in privacy
        and "Patient-derived" in privacy
    )
    record(
        checks,
        "CONF-MED-PRIVACY",
        privacy_valid,
        "Fail-closed patient-derived-data policy is present.",
    )

    host_arm64 = platform.machine().lower() == "arm64"
    record(
        checks,
        "CONF-MED-HOST-ARCH",
        host_arm64,
        "Conformance execution host is ARM64.",
    )

    github_workflows = ROOT / ".github" / "workflows"
    record(
        checks,
        "CONF-MED-NO-HOSTED-CI",
        not github_workflows.exists(),
        "GitHub Actions remain intentionally absent.",
    )

    passed = all(check["status"] == "passed" for check in checks)
    payload = {
        "schemaVersion": "1.0.0",
        "check": "medical_conformance",
        "phase": "PH-00",
        "status": "passed" if passed else "failed",
        "checks": checks,
    }
    output = arguments.output
    if not output.is_absolute():
        output = ROOT / output
    output.parent.mkdir(parents=True, exist_ok=True)
    output.write_text(
        json.dumps(payload, indent=2, sort_keys=True) + "\n",
        encoding="utf-8",
    )
    return 0 if passed else 1


if __name__ == "__main__":
    raise SystemExit(main())
