# SPDX-License-Identifier: MIT
import json
import sys
import unittest
from pathlib import Path
sys.path.insert(0, str(Path(__file__).resolve().parents[1]))
import check_consolidation_parametric_palettes as gate

class ParametricScopeTests(unittest.TestCase):
    def test_scope(self):
        self.assertEqual(gate.inventory_errors(gate.ALLOWED), [])
        for path in ['Package.swift', 'Package.resolved', 'Sources/VoxeliaMedical/MedicalPlaneColorPalette.swift', 'Tests/Old.swift']:
            self.assertTrue(gate.inventory_errors(gate.ALLOWED | {path}))

    def test_claims(self):
        record = json.loads((gate.ROOT / gate.RECORD).read_text())
        self.assertEqual(gate.record_errors(record), [])
        for key in ['copiedLegacyCode', 'inputProfileExpanded', 'acceptanceClaim', 'releaseClaim']:
            self.assertTrue(gate.record_errors(dict(record, **{key: True})))
        self.assertTrue(gate.record_errors(dict(record, sourceSHA256={})))
        self.assertTrue(gate.record_errors(dict(record, coreRevision='main')))

if __name__ == '__main__': unittest.main()
