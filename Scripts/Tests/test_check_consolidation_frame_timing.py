#!/usr/bin/env python3
# SPDX-License-Identifier: MIT
import json
import sys
import unittest
from pathlib import Path

sys.path.insert(0, str(Path(__file__).resolve().parents[1]))
import check_consolidation_frame_timing as gate


class MedicalFrameTimingBoundaryTests(unittest.TestCase):
    def test_each_source_guard_is_required(self):
        source = (gate.ROOT / gate.SOURCE).read_text()
        self.assertEqual(gate.source_errors(source), [])
        for token in gate.REQUIRED:
            with self.subTest(token=token):
                self.assertIn(token, source)
                self.assertTrue(gate.source_errors(source.replace(token, 'REMOVED')))

    def test_owner_boundaries(self):
        source = (gate.ROOT / gate.SOURCE).read_text()
        for token in ['import DICOMKit', 'import OnePixel', 'import SwiftUI', 'struct Saved: Codable {}',
                      'let clock = ContinuousClock()', 'try Task.sleep(for: .seconds(1))']:
            self.assertTrue(gate.source_errors(source + '\n' + token))

    def test_exact_dependency_alignment(self):
        before = 'revision: "' + gate.PREVIOUS_CORE + '"'
        self.assertEqual(gate.manifest_errors(before, before.replace(gate.PREVIOUS_CORE, gate.CORE)), [])
        self.assertTrue(gate.manifest_errors(before, before))
        old = {'version': 3, 'pins': [{'identity': 'voxeliacore', 'state': {'revision': gate.PREVIOUS_CORE}}]}
        new = json.loads(json.dumps(old)); new['pins'][0]['state']['revision'] = gate.CORE
        self.assertEqual(gate.lock_errors(old, new), [])
        new['pins'].append({'identity': 'unexpected'})
        self.assertTrue(gate.lock_errors(old, new))

    def test_history_and_scope_are_preserved(self):
        self.assertEqual(gate.inventory_errors(gate.ALLOWED), [])
        for path in ['Sources/VoxeliaMedical/MedicalImageFrame.swift', 'Scripts/check_consolidation_authored_locations.py']:
            self.assertTrue(gate.inventory_errors(gate.ALLOWED | {path}))

    def test_no_qualification_promotion(self):
        record = json.loads((gate.ROOT / gate.RECORD).read_text())
        self.assertEqual(gate.record_errors(record), [])
        for key in gate.TRUE_CLAIMS + gate.FALSE_CLAIMS:
            self.assertTrue(gate.record_errors(dict(record, **{key: not record[key]})))
        self.assertTrue(gate.record_errors(dict(record, coreRevision='main')))
        self.assertTrue(gate.record_errors(dict(record, sourceSHA256={})))


if __name__ == '__main__': unittest.main()
