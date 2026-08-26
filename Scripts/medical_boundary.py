#!/usr/bin/env python3
"""Fail-closed PH-00 boundary scan for VoxeliaMedical."""

from __future__ import annotations

import argparse
import json
import re
from pathlib import Path


ROOT = Path(__file__).resolve().parent.parent

SOURCE_RULES = {
    "dicomkit": re.compile(r"\bDICOMKit\b", re.IGNORECASE),
    "dicom_adapter": re.compile(r"\bDICOMAdapter\w*\b", re.IGNORECASE),
    "vtk": re.compile(r"\bVTK\w*\b", re.IGNORECASE),
    "ui": re.compile(r"\b(?:SwiftUI|UIKit|AppKit|UI|UI[A-Z]\w*)\b"),
    "application": re.compile(r"\bapplication\w*\b", re.IGNORECASE),
    "workflow": re.compile(r"\bworkflow\w*\b", re.IGNORECASE),
    "persistence": re.compile(r"\bpersist(?:ence|ent|ed|ing)?\w*\b", re.IGNORECASE),
    "pacs": re.compile(r"\bPACS\w*\b", re.IGNORECASE),
    "product_concept": re.compile(
        r"\bproduct(?:claim|default|policy|workflow|configuration|preference|"
        r"setting|capability)?s?\b",
        re.IGNORECASE,
    ),
    "medical_implementation": re.compile(
        r"\b(?:algorithm|preset|modality|anatom\w*|measurement|finding|"
        r"registration|uncertainty)\w*\b",
        re.IGNORECASE,
    ),
}

MANIFEST_RULES = {
    "dicomkit": SOURCE_RULES["dicomkit"],
    "dicom_adapter": SOURCE_RULES["dicom_adapter"],
    "vtk": SOURCE_RULES["vtk"],
    "ui": re.compile(r"\b(?:SwiftUI|UIKit|AppKit)\b"),
    "application": SOURCE_RULES["application"],
    "workflow": SOURCE_RULES["workflow"],
    "persistence": SOURCE_RULES["persistence"],
    "pacs": SOURCE_RULES["pacs"],
    "product_concept": re.compile(
        r"\bProduct(?:Claim|Default|Policy|Workflow|Configuration|Preference|"
        r"Setting|Capability)\w*\b"
    ),
}

ACCESS_DECLARATION = re.compile(
    r"^\s*(?:@\w+(?:\([^\n]*\))?\s+)*(public|open|package)\s+",
    re.MULTILINE,
)


def line_number(text: str, offset: int) -> int:
    return text.count("\n", 0, offset) + 1


def scan_text(text: str, relative_path: str, manifest: bool) -> list[dict[str, object]]:
    rules = MANIFEST_RULES if manifest else SOURCE_RULES
    findings: list[dict[str, object]] = []
    for rule, pattern in rules.items():
        for match in pattern.finditer(text):
            findings.append(
                {
                    "path": relative_path,
                    "line": line_number(text, match.start()),
                    "rule": rule,
                    "token": match.group(0),
                }
            )
    if not manifest:
        for match in ACCESS_DECLARATION.finditer(text):
            findings.append(
                {
                    "path": relative_path,
                    "line": line_number(text, match.start()),
                    "rule": "public_capability",
                    "token": match.group(1),
                }
            )
    return findings


def repository_findings() -> list[dict[str, object]]:
    paths = [ROOT / "Package.swift"]
    paths.extend(sorted((ROOT / "Sources").rglob("*.swift")))
    findings: list[dict[str, object]] = []
    for path in paths:
        relative = path.relative_to(ROOT).as_posix()
        if not path.is_file():
            findings.append(
                {
                    "path": relative,
                    "line": 0,
                    "rule": "required_file_missing",
                    "token": "",
                }
            )
            continue
        findings.extend(
            scan_text(
                path.read_text(encoding="utf-8"),
                relative,
                manifest=path.name == "Package.swift",
            )
        )
    return findings


def self_test_results() -> list[dict[str, object]]:
    injections = {
        "dicomkit": "import DICOMKit",
        "dicom_adapter": "import DICOMAdapter",
        "vtk": "struct VTKRenderer {}",
        "ui": "import SwiftUI",
        "application": "struct ApplicationPolicy {}",
        "workflow": "struct WorkflowPolicy {}",
        "persistence": "struct PersistenceStore {}",
        "pacs": "struct PACSClient {}",
        "product_concept": "struct ProductClaim {}",
        "medical_implementation": "struct PresetDefinition {}",
        "public_capability": "public struct ExposedCapability {}",
    }
    results: list[dict[str, object]] = []
    for expected_rule, source in injections.items():
        detected = {
            finding["rule"]
            for finding in scan_text(source, "injected.swift", manifest=False)
        }
        results.append(
            {
                "case": f"reject_{expected_rule}",
                "passed": expected_rule in detected,
            }
        )

    allowed_manifest = """
        products: [.library(name: "VoxeliaMedical", targets: ["VoxeliaMedical"])],
        dependencies: [],
        targets: [
            .target(name: "VoxeliaMedical"),
            .testTarget(name: "VoxeliaMedicalTests", dependencies: [
                .product(name: "VoxeliaCore", package: "VoxeliaCore")
            ])
        ]
    """
    results.append(
        {
            "case": "allow_swiftpm_product_declarations",
            "passed": not scan_text(
                allowed_manifest,
                "Package.swift",
                manifest=True,
            ),
        }
    )
    return results


def main() -> int:
    parser = argparse.ArgumentParser()
    parser.add_argument(
        "--output",
        type=Path,
        default=ROOT / ".build" / "ph00" / "medical-boundary.json",
    )
    parser.add_argument("--self-test", action="store_true")
    arguments = parser.parse_args()

    findings = repository_findings()
    self_tests = self_test_results() if arguments.self_test else []
    self_tests_passed = all(bool(item["passed"]) for item in self_tests)
    passed = not findings and self_tests_passed
    payload = {
        "schemaVersion": "1.0.0",
        "check": "medical_boundary",
        "phase": "PH-00",
        "status": "passed" if passed else "failed",
        "scannedRoots": ["Package.swift", "Sources"],
        "findings": findings,
        "selfTests": self_tests,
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
