# SPDX-License-Identifier: MIT
import json
from pathlib import Path
import sys
import unittest
sys.path.insert(0, str(Path(__file__).resolve().parents[1]))
import check_fractional_overlay as gate


class FractionalOverlayCheckTests(unittest.TestCase):
    def test_inventory(self):
        self.assertEqual(gate.inventory_errors(gate.ALLOWED), [])
        for path in ['Sources/VoxeliaMedical/MedicalFractionalSegmentation.swift',
                     'Scripts/check_fractional_segmentation.py']:
            self.assertTrue(gate.inventory_errors(gate.ALLOWED | {path}))

    def test_exact_pin_adoption(self):
        before = 'revision: "' + gate.OLD_CORE + '"'
        after = before.replace(gate.OLD_CORE, gate.CORE)
        self.assertEqual(gate.pin_errors(before, after), [])
        for changed in [before, after + '\n// unrelated', after.replace(gate.CORE, 'main')]:
            self.assertTrue(gate.pin_errors(before, changed))

    def test_contract(self):
        source = (gate.ROOT / gate.SOURCE).read_text()
        self.assertEqual(gate.contract_errors(source), [])
        for token in ['try segmentation.reference.validate(reference)', 'case .completeSource: assessment = nil',
                      'case .assessedVoxels(let mask): assessment = mask', 'volume: segment.numerators',
                      'meaning: segment.meaning, maximum: segment.maximum',
                      '!sum.overflow, sum.partialValue <= maximumRetainedPayloadBytes']:
            self.assertTrue(gate.contract_errors(source.replace(token, 'true')))
        self.assertTrue(gate.contract_errors(source + '\nimport Metal'))

    def test_claims(self):
        record = json.loads((gate.ROOT / gate.RECORD).read_text())
        self.assertEqual(gate.record_errors(record), [])
        for key in ['baseCommit', 'coreOwnsRendering', 'verifiedCoreCommit', 'acceptanceClaim', 'releaseClaim']:
            changed = dict(record)
            changed[key] = None
            self.assertTrue(gate.record_errors(changed))
