#!/usr/bin/env python3
"""Fail-closed PH-10 dependency and concept boundary scan."""

from __future__ import annotations

import argparse
import json
import re
from pathlib import Path


ROOT = Path(__file__).resolve().parent.parent
RULES = {
    "dicomkit": re.compile(r"\bDICOMKit\b"),
    "dicom_adapter": re.compile(r"\bDICOMAdapter\w*\b"),
    "legacy_renderer": re.compile(r"\b(?:OneRenderV2|OneRender|OneVoxeliaRender)\b"),
    "vtk": re.compile(r"\bVTK\w*\b"),
    "ui_framework": re.compile(r"\b(?:SwiftUI|UIKit|AppKit)\b"),
    "pacs": re.compile(r"\bPACS\w*\b"),
    "workflow_type": re.compile(r"\b\w*Workflow\w*\b"),
    "persistence_type": re.compile(r"\b\w*(?:Persistence|PersistentStore)\w*\b"),
}


def line_number(text: str, offset: int) -> int:
    return text.count("\n", 0, offset) + 1


def scan_text(text: str, relative_path: str) -> list[dict[str, object]]:
    findings: list[dict[str, object]] = []
    for rule, pattern in RULES.items():
        for match in pattern.finditer(text):
            findings.append(
                {
                    "path": relative_path,
                    "line": line_number(text, match.start()),
                    "rule": rule,
                    "token": match.group(0),
                }
            )
    return findings


def repository_findings() -> list[dict[str, object]]:
    paths = [ROOT / "Package.swift"]
    paths.extend(sorted((ROOT / "Sources").rglob("*.swift")))
    paths.extend(sorted((ROOT / "Tests").rglob("*.swift")))
    findings: list[dict[str, object]] = []
    for path in paths:
        relative = path.relative_to(ROOT).as_posix()
        if not path.is_file():
            findings.append(
                {"path": relative, "line": 0, "rule": "required_file_missing", "token": ""}
            )
            continue
        findings.extend(scan_text(path.read_text(encoding="utf-8"), relative))
    return findings


def self_test_results() -> list[dict[str, object]]:
    injections = {
        "dicomkit": "import DICOMKit",
        "dicom_adapter": "import DICOMAdapterVoxelia",
        "legacy_renderer": "import OneRenderV2",
        "vtk": "struct VTKBridge {}",
        "ui_framework": "import SwiftUI",
        "pacs": "struct PACSClient {}",
        "workflow_type": "struct ClinicalWorkflowPolicy {}",
        "persistence_type": "struct MedicalPersistenceStore {}",
    }
    results: list[dict[str, object]] = []
    for expected, source in injections.items():
        observed = {finding["rule"] for finding in scan_text(source, "injected.swift")}
        results.append({"case": f"reject_{expected}", "passed": expected in observed})
    allowed = "public struct MedicalMeasurement { public let value: Double }"
    results.append(
        {
            "case": "allow_public_medical_semantics",
            "passed": not scan_text(allowed, "allowed.swift"),
        }
    )
    return results


def main() -> int:
    parser = argparse.ArgumentParser()
    parser.add_argument(
        "--output",
        type=Path,
        default=ROOT / ".build" / "ph10" / "medical-boundary.json",
    )
    parser.add_argument("--self-test", action="store_true")
    arguments = parser.parse_args()

    findings = repository_findings()
    self_tests = self_test_results() if arguments.self_test else []
    passed = not findings and all(bool(item["passed"]) for item in self_tests)
    payload = {
        "schemaVersion": "1.0.0",
        "check": "medical_boundary",
        "phase": "PH-10",
        "status": "passed" if passed else "failed",
        "scannedRoots": ["Package.swift", "Sources", "Tests"],
        "findings": findings,
        "selfTests": self_tests,
    }
    output = arguments.output if arguments.output.is_absolute() else ROOT / arguments.output
    output.parent.mkdir(parents=True, exist_ok=True)
    output.write_text(json.dumps(payload, indent=2, sort_keys=True) + "\n", encoding="utf-8")
    return 0 if passed else 1


if __name__ == "__main__":
    raise SystemExit(main())
