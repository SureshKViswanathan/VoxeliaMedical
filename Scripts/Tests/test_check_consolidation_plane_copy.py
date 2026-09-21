# SPDX-License-Identifier: MIT
import json
from pathlib import Path
import sys
import unittest
sys.path.insert(0, str(Path(__file__).resolve().parents[1]))
import check_consolidation_plane_copy as check


class PlaneCopyCheckTests(unittest.TestCase):
    def test_historical_files_protected(self):
        self.assertEqual(check.inventory_errors(check.ALLOWED), [])
        for path in ['Sources/VoxeliaMedical/MedicalSegmentation.swift',
                     'Scripts/check_consolidation_brush.py', 'Governance/CONSOLIDATION_BRUSH.json']:
            self.assertTrue(check.inventory_errors(check.ALLOWED | {path}))

    def test_source_binding_assessment_and_budgets_required(self):
        source = (check.ROOT / check.SOURCE).read_text()
        self.assertEqual(check.source_errors(source), [])
        for token in ['try Task.checkCancellation()',
                      'try segment.reference.validate(.init(source: source))',
                      'segment.mask.geometry == geometry', 'assessment.geometry == geometry',
                      'maximumAssignmentsPerMask = maximumVoxelAssignments / copies',
                      'try assessment.copyingPlane(request, maximumPlanes: maximumPlanes,',
                      '!output.overflow, !additional.overflow',
                      'additional.partialValue <= maximumAdditionalMaskBytes',
                      'maximumValidationBytes: validationBytes']:
            with self.subTest(token=token):
                self.assertIn(token, source)
                self.assertTrue(check.source_errors(source.replace(token, 'true')))
        self.assertTrue(check.source_errors(source + '\nimport SwiftUI'))

    def test_exact_successor_claims(self):
        record = json.loads((check.ROOT / check.RECORD).read_text())
        self.assertEqual(check.record_errors(record), [])
        for key in ['baseCommit', 'coreRevision', 'sourceBoundPlaneCopy',
                    'explicitAssessment', 'coreOwnedCopying', 'acceptanceClaim']:
            self.assertTrue(check.record_errors(dict(record, **{key: None})))
        self.assertTrue(check.record_errors(dict(record, sourceSHA256={})))


if __name__ == '__main__':
    unittest.main()
