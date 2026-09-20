# SPDX-License-Identifier: MIT
import json
from pathlib import Path
import sys
import unittest
sys.path.insert(0, str(Path(__file__).resolve().parents[1]))
import check_consolidation_brush as check


class MedicalBrushCheckTests(unittest.TestCase):
    def test_historical_runtime_and_governance_are_frozen(self):
        self.assertEqual(check.inventory_errors(check.ALLOWED), [])
        for path in ['Sources/VoxeliaMedical/MedicalSegmentationEditingPlan.swift',
                     'Tests/VoxeliaMedicalTests/MedicalSegmentationEditingTests.swift',
                     'Scripts/check_consolidation_mask_editing.py']:
            self.assertTrue(check.inventory_errors(check.ALLOWED | {path}))

    def test_source_coverage_budget_and_owner_mutations_refuse(self):
        source = (check.ROOT / check.SOURCE).read_text()
        self.assertEqual(check.source_errors(source), [])
        for token in ['try Task.checkCancellation()', 'try segment.reference.validate(reference)',
                      'segment.mask.geometry == geometry', 'coverage = segment.coverage',
                      'slab.mode == .slice', 'physical.reserveCapacity(points.count)',
                      'maximumPoints <= Int.max / MemoryLayout<FinitePoint2D>.stride',
                      'maximumEdits <= maximumEditBytes / MemoryLayout<VoxelMembershipEdit>.stride',
                      'try imageGeometry.measurementLocation', 'try stroke.assignments',
                      'try assessment.contains', 'throw MedicalSegmentationRefusal.selectionOutsideCoverage']:
            with self.subTest(token=token):
                self.assertIn(token, source)
                self.assertTrue(check.source_errors(source.replace(token, 'REMOVED')))

    def test_record_binds_exact_owners_and_rejects_qualification_claims(self):
        record = json.loads((check.ROOT / check.RECORD).read_text())
        self.assertEqual(check.record_errors(record), [])
        for key in ['baseCommit', 'coreRevision', 'explicitAssessment', 'coreOwnedRasterization', 'releaseClaim']:
            self.assertTrue(check.record_errors(dict(record, **{key: None})))
        self.assertTrue(check.record_errors(dict(record, sourceSHA256={})))
        self.assertTrue(check.record_errors(dict(record, inputProfileExpanded=0)))


if __name__ == '__main__':
    unittest.main()
