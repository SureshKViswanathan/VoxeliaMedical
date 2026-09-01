#!/usr/bin/env python3
"""Verify the PH-10 VoxeliaMedical repository contract."""

from __future__ import annotations

import argparse
import hashlib
import json
import re
import subprocess
from pathlib import Path
from typing import Any


ROOT = Path(__file__).resolve().parent.parent
CORE_URL = "https://github.com/Raster-Lab/VoxeliaCore.git"
CORE_REVISION = "a8ee0bf95ea697c021d02262d036b7a74876b9ec"
CORE_SOURCE_LABEL = "accepted_d90_packaged_metal_resource_main"
D87_CORE_REVISION = "2592f0b1a49ff7706918451cebadfc07c219679a"
D87_SOURCE_LABEL = "accepted_post_ph12_d87_release_lifetime_correctness_main"
CORE_LICENCE_SHA256 = "744cf02040db2b51c4615804aceb0c8b812f8fc753369615a5d5c240f07bbdcf"
RESOLVED_ORIGIN_HASH = "689fd9175dbc896800f6b80067a313004d52521cfafa3d5771bbbc21b7f395f0"
D83_ADR_SHA256 = "d7a80f7f20164d71a7faf14430dcff3939425a704e6a1c3f681a4fa6d457ec26"
D86_ADR_SHA256 = "d2c84c17349150db40b965762956f3f7a8b1457787bb4c6050cb8cfc76136f28"
D87_ADR_SHA256 = "2d7ea18f0fe5dc963e1e65707dabc0b9ffbe03e771ef528e75f3171c91b02b83"
D90_ADR_SHA256 = "37ac48745beb66795bf9242405b9683eeb98f31b1942b106febfdc26c6429f43"
VALIDATION_REVISION = "535b14823eb6da897f05c79bab15d28aa464bfdb"
EXPECTED_PRODUCTS = {"VoxeliaCore", "VoxeliaSpatial", "VoxeliaImaging", "VoxeliaRendering"}
FORBIDDEN = {
    "DICOMKit",
    "DICOMAdapter",
    "VoxeliaValidation",
    "OneRender",
    "OneRenderV2",
    "OneVoxeliaRender",
    "VTK",
}


def load_json(relative: str) -> dict[str, Any]:
    value = json.loads((ROOT / relative).read_text(encoding="utf-8"))
    if not isinstance(value, dict):
        raise ValueError(f"{relative} must contain an object")
    return value


def record(checks: list[dict[str, object]], identifier: str, passed: bool, detail: str) -> None:
    checks.append(
        {"id": identifier, "status": "passed" if passed else "failed", "detail": detail}
    )


def dump_manifest() -> dict[str, Any]:
    result = subprocess.run(
        ["swift", "package", "dump-package"],
        cwd=ROOT,
        check=True,
        capture_output=True,
        text=True,
    )
    return json.loads(result.stdout)


def strict_memory_safety(target: dict[str, Any]) -> bool:
    return any(
        isinstance(setting, dict)
        and isinstance(setting.get("kind"), dict)
        and "strictMemorySafety" in setting["kind"]
        for setting in target.get("settings", [])
    )


def dependency_record(manifest: dict[str, Any]) -> tuple[str, str, str]:
    dependencies = manifest.get("dependencies", [])
    if len(dependencies) != 1:
        return "", "", ""
    source = dependencies[0].get("sourceControl", [])
    if len(source) != 1:
        return "", "", ""
    item = source[0]
    remote = item.get("location", {}).get("remote", [])
    url = remote[0].get("urlString", "") if len(remote) == 1 else ""
    requirement = item.get("requirement", {})
    if not isinstance(requirement, dict) or len(requirement) != 1:
        return str(url), "", ""
    kind, values = next(iter(requirement.items()))
    value = values[0] if isinstance(values, list) and len(values) == 1 else ""
    return str(url), str(kind), str(value)


def product_dependencies(target: dict[str, Any]) -> set[str]:
    products: set[str] = set()
    for dependency in target.get("dependencies", []):
        product = dependency.get("product", []) if isinstance(dependency, dict) else []
        if len(product) >= 2 and str(product[1]).lower() == "voxeliacore":
            products.add(str(product[0]))
    return products


def sha256(text: str) -> str:
    return hashlib.sha256(text.encode("utf-8")).hexdigest()


def main() -> int:
    parser = argparse.ArgumentParser()
    parser.add_argument(
        "--output",
        type=Path,
        default=ROOT / ".build" / "ph10" / "conformance-checks.json",
    )
    arguments = parser.parse_args()
    checks: list[dict[str, object]] = []

    try:
        manifest = dump_manifest()
        controlled = load_json("Docs/CONTROLLED_INPUT.json")
        requirements = load_json("Governance/REQUIREMENTS.json")
        ownership = load_json("Governance/API_OWNERSHIP.json")
        allowlist = load_json("Governance/DEPENDENCY_ALLOWLIST.json")
        reuse = load_json("Governance/REUSE_LEDGER.json")
        resolved = load_json("Package.resolved")
        notice = (ROOT / "THIRD_PARTY_NOTICES.md").read_text(encoding="utf-8")
        d83_adr = (ROOT / "Docs/ADR/0003-optimized-core-residency-pin.md").read_text(
            encoding="utf-8"
        )
        d86_adr = (
            ROOT / "Docs/ADR/0004-d86-resident-frame-parameter-packing-pin.md"
        ).read_text(encoding="utf-8")
        d87_adr = (
            ROOT / "Docs/ADR/0005-d87-optimized-release-correctness-pin.md"
        ).read_text(encoding="utf-8")
        d90_adr = (
            ROOT / "Docs/ADR/0006-d90-packaged-metal-resource-pin.md"
        ).read_text(encoding="utf-8")
    except (OSError, ValueError, json.JSONDecodeError, subprocess.CalledProcessError) as error:
        record(checks, "CONF-MED-INPUTS", False, type(error).__name__)
        manifest = controlled = requirements = ownership = allowlist = reuse = resolved = {}
        notice = d83_adr = d86_adr = d87_adr = d90_adr = ""
    else:
        record(checks, "CONF-MED-INPUTS", True, "Manifest and governance inputs parsed.")

    platforms = {
        item.get("platformName"): item.get("version")
        for item in manifest.get("platforms", [])
        if isinstance(item, dict)
    }
    targets = {item.get("name"): item for item in manifest.get("targets", []) if isinstance(item, dict)}
    products = manifest.get("products", [])
    topology_ok = (
        manifest.get("name") == "VoxeliaMedical"
        and manifest.get("toolsVersion", {}).get("_version") == "6.2.0"
        and manifest.get("swiftLanguageVersions") == ["6"]
        and platforms == {"macos": "15.0", "ios": "18.0", "tvos": "18.0", "visionos": "2.0"}
        and len(products) == 1
        and products[0].get("name") == "VoxeliaMedical"
        and products[0].get("targets") == ["VoxeliaMedical"]
        and set(targets) == {"VoxeliaMedical", "VoxeliaMedicalTests"}
        and targets.get("VoxeliaMedical", {}).get("type") == "regular"
        and targets.get("VoxeliaMedicalTests", {}).get("type") == "test"
        and strict_memory_safety(targets.get("VoxeliaMedical", {}))
        and strict_memory_safety(targets.get("VoxeliaMedicalTests", {}))
    )
    record(checks, "CONF-MED-MANIFEST", topology_ok, "Package topology and platform floor match PH-10.")

    url, requirement_kind, revision = dependency_record(manifest)
    pins = resolved.get("pins", [])
    pin = pins[0] if len(pins) == 1 and isinstance(pins[0], dict) else {}
    state = pin.get("state", {}) if isinstance(pin, dict) else {}
    allow_packages = allowlist.get("packageDependencies", [])
    allow = allow_packages[0] if len(allow_packages) == 1 else {}
    dependencies_ok = (
        url == CORE_URL
        and requirement_kind == "revision"
        and revision == CORE_REVISION
        and product_dependencies(targets.get("VoxeliaMedical", {})) == EXPECTED_PRODUCTS
        and resolved.get("originHash") == RESOLVED_ORIGIN_HASH
        and pin.get("identity") == "voxeliacore"
        and pin.get("kind") == "remoteSourceControl"
        and pin.get("location") == CORE_URL
        and state == {"revision": CORE_REVISION}
        and allow.get("identity") == "VoxeliaCore"
        and allow.get("url") == CORE_URL
        and allow.get("resolvedRevision") == CORE_REVISION
        and allow.get("requirement", {}).get("type") == "revision"
        and allow.get("requirement", {}).get("value") == CORE_REVISION
        and allow.get("allowedConsumers") == ["VoxeliaMedical", "VoxeliaMedicalTests"]
        and set(allowlist.get("forbiddenPackageIdentities", [])) == FORBIDDEN
        and allowlist.get("externalDependencies") == []
    )
    record(checks, "CONF-MED-DEPENDENCIES", dependencies_ok, "Only exact accepted Core products are linked.")

    upstream_dependencies = controlled.get("upstreamProductionDependencies", [])
    upstream = upstream_dependencies[0] if len(upstream_dependencies) == 1 else {}
    provenance_ok = upstream == {
        "repository": "Raster-Lab/VoxeliaCore",
        "url": CORE_URL,
        "requirement": "revision",
        "revision": CORE_REVISION,
        "truthState": CORE_SOURCE_LABEL,
    }
    record(
        checks,
        "CONF-MED-PROVENANCE",
        provenance_ok,
        "Core revision and accepted D90 source label are exact.",
    )

    expected_notice_row = (
        f"| VoxeliaCore | `{CORE_REVISION}` | Direct | MIT; licence SHA-256 "
        f"`{CORE_LICENCE_SHA256}` |"
    )
    core_notice_rows = [
        line for line in notice.splitlines() if line.startswith("| VoxeliaCore |")
    ]
    notice_ok = core_notice_rows == [expected_notice_row]
    record(
        checks,
        "CONF-MED-NOTICE",
        notice_ok,
        "The current direct Core revision and licence digest are noticed exactly once.",
    )

    history_ok = (
        sha256(d83_adr) == D83_ADR_SHA256
        and sha256(d86_adr) == D86_ADR_SHA256
    )
    record(
        checks,
        "CONF-MED-HISTORY",
        history_ok,
        "The D83 and D86 predecessor decisions remain byte-identical historical evidence.",
    )

    d87_decision_ok = (
        sha256(d87_adr) == D87_ADR_SHA256
        and D87_CORE_REVISION in d87_adr
        and D87_SOURCE_LABEL in d87_adr
        and "compatibility-only" in d87_adr
        and "no compiler-causality claim" in d87_adr
    )
    record(
        checks,
        "CONF-MED-D87-DECISION",
        d87_decision_ok,
        "The additive D87 compatibility decision binds the current Core source.",
    )

    d90_decision_ok = (
        sha256(d90_adr) == D90_ADR_SHA256
        and CORE_REVISION in d90_adr
        and "dependency-only compatibility change" in d90_adr
        and "No Medical" in d90_adr
    )
    record(
        checks,
        "CONF-MED-D90-DECISION",
        d90_decision_ok,
        "The D90 compatibility decision binds the packaged-resource Core successor.",
    )

    governance_ok = (
        controlled.get("phase") == "PH-10"
        and controlled.get("canonicalValidation", {}).get("acceptedCommit") == VALIDATION_REVISION
        and provenance_ok
        and requirements.get("phase") == "PH-10"
        and len(requirements.get("requirements", [])) == 10
        and all(item.get("truthState") == "implemented" for item in requirements.get("requirements", []))
        and ownership.get("phase") == "PH-10"
        and ownership.get("namespace") == "API-MED"
        and allowlist.get("phase") == "PH-10"
        and reuse.get("phase") == "PH-10"
        and reuse.get("entries", [{}])[0].get("copiedCode") is False
        and reuse.get("entries", [{}])[0].get("productionDependency") is False
    )
    record(checks, "CONF-MED-GOVERNANCE", governance_ok, "PH-10 requirements, ownership and knowledge reuse are bound.")

    swift_files = sorted((ROOT / "Sources").rglob("*.swift")) + sorted((ROOT / "Tests").rglob("*.swift"))
    source_text = "\n".join(path.read_text(encoding="utf-8") for path in sorted((ROOT / "Sources").rglob("*.swift")))
    source_ok = (
        len(swift_files) >= 10
        and all(path.read_text(encoding="utf-8").startswith("// SPDX-License-Identifier: MIT\n") for path in swift_files)
        and "#error(\"VoxeliaMedical supports ARM64 only.\")" in source_text
        and "public struct MedicalMeasurement" in source_text
        and "public struct MedicalRenderingPreset" in source_text
        and "public enum MedicalRefusalRegistry" in source_text
    )
    record(checks, "CONF-MED-SOURCE", source_ok, "SPDX, platform guards and PH-10 symbol families are present.")

    refusal_codes = re.findall(r'\("(VOX-MED-[0-9]{3})"', source_text)
    refusal_ok = len(refusal_codes) == 14 and len(set(refusal_codes)) == 14
    record(checks, "CONF-MED-REFUSALS", refusal_ok, "Medical refusal identities are complete and unique.")

    privacy = (ROOT / "PRIVACY.md").read_text(encoding="utf-8")
    privacy_ok = all(
        token in privacy
        for token in [
            "Patient-derived data",
            "prohibited from Git",
            "DICOM PS3.15",
            "remain local",
        ]
    )
    record(checks, "CONF-MED-PRIVACY", privacy_ok, "Repository and protected-local data rules remain fail closed.")

    agent_result = subprocess.run(
        ["git", "ls-files", "*AGENTS.md"],
        cwd=ROOT,
        check=True,
        capture_output=True,
        text=True,
    )
    agent_files = sorted(line for line in agent_result.stdout.splitlines() if line)
    record(checks, "CONF-MED-INSTRUCTIONS", agent_files == ["AGENTS.md"], "One root instruction file controls the repository.")

    passed = all(item["status"] == "passed" for item in checks)
    payload = {
        "schemaVersion": "1.0.0",
        "check": "medical_conformance",
        "phase": "PH-10",
        "status": "passed" if passed else "failed",
        "checks": checks,
    }
    output = arguments.output if arguments.output.is_absolute() else ROOT / arguments.output
    output.parent.mkdir(parents=True, exist_ok=True)
    output.write_text(json.dumps(payload, indent=2, sort_keys=True) + "\n", encoding="utf-8")
    return 0 if passed else 1


if __name__ == "__main__":
    raise SystemExit(main())
