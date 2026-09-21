# SPDX-License-Identifier: MIT
import copy
import json
from pathlib import Path
import sys
import unittest
sys.path.insert(0, str(Path(__file__).resolve().parents[1]))
import check_fractional_segmentation as gate


class FractionalGateTests(unittest.TestCase):
    def test_inventory(self):
        self.assertEqual(gate.inventory_errors(gate.ALLOWED), [])
        for path in ['Package.swift', 'Package.resolved', 'Sources/VoxeliaMedical/MedicalSegmentation.swift',
                     'Scripts/check_segment_role.py', 'Governance/SEGMENT_ROLE.json']:
            self.assertTrue(gate.inventory_errors(gate.ALLOWED | {path}))

    def test_claims_and_digests(self):
        record = json.loads((gate.ROOT / gate.RECORD).read_text())
        self.assertEqual(gate.record_errors(record), [])
        for key, value in [('baseCommit', 'wrong'), ('exactFractionalSemantics', False),
                           ('inputProfileExpanded', True), ('acceptanceClaim', True),
                           ('releaseClaim', True), ('sourceSHA256', {})]:
            changed = dict(record, **{key: value})
            self.assertTrue(gate.record_errors(changed))
        read = lambda path: (gate.ROOT / path).read_bytes()
        self.assertEqual(gate.source_errors(record, read), [])
        for target in gate.BOUND:
            self.assertTrue(gate.source_errors(record,
                lambda path: read(path) + (b'mutation' if path == target else b'')))

    def test_ledger(self):
        prior = {'items': [{'id': 'old'}], 'version': 1}
        successor = {'items': [{'id': 'old'}, {'id': 'exact-fractional-segment'}], 'version': 1}
        self.assertEqual(gate.ledger_errors(prior, successor), [])
        for changed in [prior, dict(successor, version=2),
                        dict(successor, items=[{'id': 'rewritten'}, {'id': 'exact-fractional-segment'}])]:
            self.assertTrue(gate.ledger_errors(prior, changed))

    def test_candidate(self):
        self.assertEqual(gate.evaluate(gate.ROOT), [])
