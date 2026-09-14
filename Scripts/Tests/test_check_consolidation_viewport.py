#!/usr/bin/env python3
# SPDX-License-Identifier: MIT
import json
import sys
import unittest
from pathlib import Path

sys.path.insert(0, str(Path(__file__).resolve().parents[1]))
import check_consolidation_viewport as gate


class MedicalViewportBoundaryTests(unittest.TestCase):
    def setUp(self):
        self.source = (gate.ROOT / gate.SOURCE).read_text()

    def test_generic_geometry_has_one_owner(self):
        self.assertEqual(gate.source_errors(self.source), [])
        for token in ['import Metal', 'import DICOMAdapter', 'import AppKit', 'import OneRender',
                      'min(width, height)', 'sin(angle)', 'ScalarGridSampling.execute(request)']:
            with self.subTest(token=token):
                self.assertTrue(gate.source_errors(self.source + '\n' + token))

    def test_applicability_and_identity_are_not_optional(self):
        for token in ['ScalarPlaneViewport(referenceGrid: referencePrescription.grid,',
                      'coordinateSpaceIdentity: referencePrescription.coordinateSpaceIdentity',
                      'convention: referencePrescription.convention',
                      'encoder.append(geometry.contentIdentity)',
                      'encoder.append(referencePrescription.coordinateSpaceIdentity.digest)',
                      'encoder.append(referencePrescription.convention.positiveX.rawValue)',
                      'encoder.append(referencePrescription.convention.positiveY.rawValue)',
                      'encoder.append(referencePrescription.convention.positiveZ.rawValue)']:
            with self.subTest(token=token):
                self.assertTrue(gate.source_errors(self.source.replace(token, 'removed')))

    def test_exact_manifest_repin_only(self):
        before = 'revision: "' + gate.PREVIOUS_CORE + '"'
        after = 'revision: "' + gate.CORE + '"'
        self.assertEqual(gate.manifest_errors(before, after), [])
        for changed in [before, after + '\nimport Metal', after.replace(gate.CORE, 'main')]:
            self.assertTrue(gate.manifest_errors(before, changed))

    def test_lock_cannot_add_or_retarget_a_dependency(self):
        before = {'pins': [{'identity': 'voxeliacore', 'location': 'https://github.com/Raster-Lab/VoxeliaCore.git',
                            'state': {'revision': gate.PREVIOUS_CORE}}], 'version': 3}
        after = json.loads(json.dumps(before))
        after['pins'][0]['state'] = {'revision': gate.CORE}
        self.assertEqual(gate.lock_errors(before, after), [])
        changed = json.loads(json.dumps(after))
        changed['pins'][0]['location'] = 'elsewhere'
        self.assertTrue(gate.lock_errors(before, changed))
        changed = json.loads(json.dumps(after))
        changed['pins'].append({'identity': 'other'})
        self.assertTrue(gate.lock_errors(before, changed))
        self.assertTrue(gate.lock_errors(before, dict(after, extra='unexpected')))

    def test_scope_cannot_claim_cutover(self):
        record = json.loads((gate.ROOT / gate.RECORD).read_text())
        self.assertEqual(gate.record_errors(record), [])
        for key in ['sourceCopiedFromLegacy', 'activeSelectionMade', 'acceptanceClaim', 'releaseClaim', 'liveProductAdoptionClaim']:
            self.assertTrue(gate.record_errors(dict(record, **{key: True})))


if __name__ == '__main__': unittest.main()
