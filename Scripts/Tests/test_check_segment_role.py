# SPDX-License-Identifier: MIT
import json
from pathlib import Path
import sys
import unittest
sys.path.insert(0, str(Path(__file__).resolve().parents[1]))
import check_segment_role as check


class SegmentRoleCheckTests(unittest.TestCase):
    def before(self, path):
        result = check.command(check.ROOT, 'git', 'show', check.BASE + ':' + path)
        self.assertEqual(result.returncode, 0)
        return result.stdout

    def test_scope_preserves_dependencies_old_tests_and_history(self):
        self.assertEqual(check.inventory_errors(check.ALLOWED), [])
        for path in ['Package.swift', 'Package.resolved', 'Scripts/check_consolidation_plane_copy.py',
                     'Tests/VoxeliaMedicalTests/MedicalSegmentationTests.swift']:
            self.assertTrue(check.inventory_errors(check.ALLOWED | {path}))

    def test_only_explicit_role_changes_segment(self):
        before = self.before(check.SEGMENT)
        after = (check.ROOT / check.SEGMENT).read_text()
        self.assertEqual(check.segment_errors(before, after), [])
        for token in ['role: MedicalSegmentRole = .region', 'self.role = role',
                      'voxelia.medical.background-segment.v1',
                      'guard outside.selectedVoxelCount == 0']:
            self.assertIn(token, after)
            self.assertTrue(check.segment_errors(before, after.replace(token, 'changed')))

    def test_edit_and_copy_only_forward_role(self):
        for path in check.PLANS:
            before = self.before(path)
            after = (check.ROOT / path).read_text()
            self.assertEqual(check.plan_errors(before, after), [])
            self.assertTrue(check.plan_errors(before, after.replace('role: segment.role', 'role: .region')))
            self.assertTrue(check.plan_errors(before, after.replace('try Task.checkCancellation()', '')))

    def test_claims_are_bounded(self):
        record = json.loads((check.ROOT / check.RECORD).read_text())
        self.assertEqual(check.record_errors(record), [])
        for key in ['baseCommit', 'explicitSegmentRole', 'inputProfileExpanded', 'acceptanceClaim', 'releaseClaim']:
            self.assertTrue(check.record_errors(dict(record, **{key: None})))
        self.assertTrue(check.record_errors(dict(record, sourceSHA256={})))


if __name__ == '__main__': unittest.main()
