#!/usr/bin/env python3
"""Deterministic text hygiene checks for repository-controlled files."""

from __future__ import annotations

import argparse
import json
import subprocess
from pathlib import Path


ROOT = Path(__file__).resolve().parent.parent


def controlled_paths() -> list[Path]:
    result = subprocess.run(
        [
            "git",
            "ls-files",
            "--cached",
            "--others",
            "--exclude-standard",
            "-z",
        ],
        cwd=ROOT,
        check=True,
        capture_output=True,
    )
    return [
        ROOT / entry.decode("utf-8")
        for entry in result.stdout.split(b"\0")
        if entry
    ]


def main() -> int:
    parser = argparse.ArgumentParser()
    parser.add_argument(
        "--output",
        type=Path,
        default=ROOT / ".build" / "ph10" / "repository-lint.json",
    )
    arguments = parser.parse_args()

    findings: list[dict[str, object]] = []
    scanned = 0
    for path in controlled_paths():
        if not path.is_file():
            continue
        relative = path.relative_to(ROOT).as_posix()
        data = path.read_bytes()
        if b"\0" in data:
            continue
        scanned += 1
        try:
            text = data.decode("utf-8")
        except UnicodeDecodeError:
            findings.append({"path": relative, "rule": "invalid_utf8"})
            continue
        if text and not text.endswith("\n"):
            findings.append({"path": relative, "rule": "missing_final_newline"})
        if "\r" in text:
            findings.append({"path": relative, "rule": "carriage_return"})
        for number, line in enumerate(text.splitlines(), start=1):
            if line.endswith((" ", "\t")):
                findings.append(
                    {
                        "path": relative,
                        "line": number,
                        "rule": "trailing_whitespace",
                    }
                )

    passed = not findings
    payload = {
        "schemaVersion": "1.0.0",
        "check": "repository_lint",
        "phase": "PH-10",
        "status": "passed" if passed else "failed",
        "scannedFileCount": scanned,
        "findings": findings,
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
