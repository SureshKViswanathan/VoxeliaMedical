#!/usr/bin/env python3
# SPDX-License-Identifier: MIT
import sys
import unittest
from pathlib import Path

sys.path.insert(0, str(Path(__file__).resolve().parents[1]))
from check_consolidation_reformat import source_errors


class ReformatBoundaryTests(unittest.TestCase):
    def setUp(self):
        self.source = (Path(__file__).resolve().parents[2] / "Sources/VoxeliaMedical/MedicalReformatPlan.swift").read_text()

    def test_medical_plans_have_no_outward_owner_or_executor(self):
        self.assertEqual(source_errors(self.source), [])
        for module in ("VoxeliaCPU", "VoxeliaMetal", "DICOMAdapter", "DICOMKit", "AppKit", "OneRender"):
            with self.subTest(module=module):
                self.assertTrue(source_errors(self.source + "\nimport " + module))
        self.assertTrue(source_errors(self.source + "\nlet result = ScalarGridSampling.execute(request)"))

    def test_missing_source_space_or_work_admission_refuses(self):
        for token in ("try field.requireSourceVolume()", "try source.field.requireSourceVolume()",
                      "source.coordinateSpaceIdentity == prescription.coordinateSpaceIdentity",
                      "source.convention == prescription.convention", "count <= maximumSamples"):
            with self.subTest(token=token):
                self.assertTrue(source_errors(self.source.replace(token, "removed")))


if __name__ == "__main__":
    unittest.main()
