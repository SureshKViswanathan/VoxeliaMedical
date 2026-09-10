#!/usr/bin/env python3
# SPDX-License-Identifier: MIT
import json
from pathlib import Path
import sys
import unittest
sys.path.insert(0, str(Path(__file__).resolve().parents[1]))
import check_consolidation_segmentation_plane as gate


class SegmentationPlaneBoundaryTests(unittest.TestCase):
    def test_live_contract(self):
        self.assertEqual(gate.evaluate(gate.ROOT), [])

    def test_graph_and_predecessor_sources_stay_frozen(self):
        for path in ['Package.swift', 'Package.resolved', 'Sources/VoxeliaMedical/MedicalSegmentation.swift',
                     'Tests/VoxeliaMedicalTests/MedicalSegmentationTests.swift',
                     'Scripts/check_consolidation_plane_masking_alignment.py']:
            self.assertTrue(gate.inventory_errors([path]))

    def test_scope_does_not_claim_execution_or_adoption(self):
        record = json.loads((gate.ROOT / gate.RECORD).read_text())
        self.assertEqual(gate.record_errors(record), [])
        for key in ['copiedLegacyCode', 'rendererAdded', 'samplerAdded', 'sourceParsingAdded',
                    'acceptanceClaim', 'releaseClaim', 'productAdopted']:
            self.assertTrue(gate.record_errors(dict(record, **{key: True})))

    def test_source_projection_assessment_budget_and_identity_mutations(self):
        source = (gate.ROOT / gate.SOURCE).read_text()
        self.assertEqual(gate.source_errors(source), [])
        for token in ['try segmentation.reference.validate(reference)',
                      'sourceFieldIdentity: reformat.request.field.fieldIdentity',
                      'selected.insert(appearance.identifier).inserted', 'selected.count <= maximumSelectedSegments',
                      'indices.count == selected.count', 'maximumPackedBytes: maximumPackedBytes',
                      'visibleOutsideMask: false', 'depth = reformat.slab.depth', 'reduction = .all',
                      'assessedVoxelCount = segment.assessedVoxelCount', 'encoder.append(projection.rawValue)',
                      'encoder.append(assessment.identifier.rawValue)']:
            with self.subTest(token=token):
                self.assertIn(token, source)
                self.assertTrue(gate.source_errors(source.replace(token, 'bypass', 1)))
        for token in ['import Metal', 'import DICOMAdapter', 'import OneRender', 'let bytes: [UInt8]']:
            self.assertTrue(gate.source_errors(source + '\n' + token))


if __name__ == '__main__': unittest.main()
