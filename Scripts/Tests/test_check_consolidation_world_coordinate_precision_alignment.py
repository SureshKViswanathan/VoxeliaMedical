#!/usr/bin/env python3
# SPDX-License-Identifier: MIT
import json
import sys
import unittest
from pathlib import Path

sys.path.insert(0, str(Path(__file__).resolve().parents[1]))
import check_consolidation_world_coordinate_precision_alignment as gate


class PlanePrecisionAlignmentBoundaryTests(unittest.TestCase):
    def test_exact_manifest_change(self):
        before = 'revision: "' + gate.PREVIOUS_CORE + '"'
        after = 'revision: "' + gate.CORE + '"'
        self.assertEqual(gate.manifest_errors(before, after), [])
        for changed in [before, after + '\nimport VoxeliaMedical', after.replace(gate.CORE, 'main')]:
            self.assertTrue(gate.manifest_errors(before, changed))

    def test_resolver_retains_every_other_dependency(self):
        before = {'pins': [{'identity': 'voxeliacore', 'state': {'revision': gate.PREVIOUS_CORE}},
                          {'identity': 'dicomkit', 'state': {'version': '2.2.12'}}], 'version': 3}
        after = json.loads(json.dumps(before))
        after['pins'][0]['state'] = {'revision': gate.CORE}
        self.assertEqual(gate.lock_errors(before, after), [])
        changed = json.loads(json.dumps(after))
        changed['pins'][1]['state'] = {'version': '2.2.13'}
        self.assertTrue(gate.lock_errors(before, changed))
        self.assertTrue(gate.lock_errors(before, dict(after, extra='unexpected')))

    def test_sources_tests_and_previous_evidence_are_frozen(self):
        self.assertEqual(gate.inventory_errors(gate.ALLOWED), [])
        for path in ['Sources/DICOMAdapter/Parser.swift', 'Tests/OldFixture.swift',
                     'Docs/Governance/CONSOLIDATION_AFFINE_SOURCE_EVIDENCE.json',
                     'Scripts/check_consolidation_affine_source_evidence.py']:
            self.assertTrue(gate.inventory_errors(gate.ALLOWED | {path}))

    def test_dependency_alignment_cannot_claim_new_translation(self):
        record = json.loads((gate.ROOT / gate.RECORD).read_text())
        self.assertEqual(gate.record_errors(record), [])
        for key in ['medicalBehaviorChanged', 'inputProfileExpanded', 'acceptanceClaim', 'releaseClaim']:
            self.assertTrue(gate.record_errors(dict(record, **{key: True})))
        self.assertTrue(gate.record_errors(dict(record, coreRevision='main')))


if __name__ == '__main__': unittest.main()
