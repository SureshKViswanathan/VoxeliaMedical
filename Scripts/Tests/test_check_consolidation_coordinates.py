#!/usr/bin/env python3
# SPDX-License-Identifier: MIT
import json
from pathlib import Path
import sys
import unittest
sys.path.insert(0, str(Path(__file__).resolve().parents[1]))
import check_consolidation_coordinates as gate
class CoordinatesTests(unittest.TestCase):
    def test_live_contract(self):
        self.assertEqual(gate.evaluate(gate.ROOT), [])
    def test_exact_dependency(self):
        before = gate.command(gate.ROOT, 'git', 'show', gate.BASE + ':Package.swift').stdout
        after = (gate.ROOT / 'Package.swift').read_text()
        self.assertEqual(gate.manifest_errors(before, after), [])
        self.assertTrue(gate.manifest_errors(before, after + '\nextra'))
    def test_scope_and_records(self):
        self.assertTrue(gate.inventory_errors(['Sources/Unexpected.swift']))
        record = json.loads((gate.ROOT / gate.RECORD).read_text())
        self.assertTrue(gate.record_errors(dict(record, acceptanceClaim=True)))
    def test_source_boundary_and_binding(self):
        source = (gate.ROOT / 'Sources/VoxeliaMedical/MedicalImageGeometry.swift').read_text()
        for token in ['import DICOMAdapter', 'import AppKit', 'storedInteger(at: 0)']:
            self.assertTrue(gate.source_errors(source + '\n' + token))
        self.assertTrue(gate.source_errors(source.replace('slab.thicknessMM == 0', 'true')))

if __name__ == "__main__": unittest.main()
