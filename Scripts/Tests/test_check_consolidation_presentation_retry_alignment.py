# SPDX-License-Identifier: MIT
import copy
import sys
import unittest
from pathlib import Path
sys.path.insert(0, str(Path(__file__).resolve().parents[1]))
from check_consolidation_presentation_retry_alignment import CORE, PREVIOUS_CORE, manifest_errors, lock_errors

class ContextAlignmentTests(unittest.TestCase):
    def test_manifest_admits_only_the_exact_owner_revision(self):
        old = 'revision: "' + PREVIOUS_CORE + '"'
        new = old.replace(PREVIOUS_CORE, CORE)
        self.assertEqual(manifest_errors(old, new), [])
        self.assertTrue(manifest_errors(old, old))
        self.assertTrue(manifest_errors(old, new + '\n.product(name: "VoxeliaMetal")'))

    def test_lock_cannot_add_or_change_another_dependency(self):
        old = dict(version=3, pins=[dict(identity='voxeliacore', location='remote', state=dict(revision=PREVIOUS_CORE))])
        new = copy.deepcopy(old); new['pins'][0]['state']['revision'] = CORE
        self.assertEqual(lock_errors(old, new), [])
        new['pins'].append(dict(identity='renderer', state=dict(revision='other')))
        self.assertTrue(lock_errors(old, new))
        self.assertTrue(lock_errors(old, old))

if __name__ == '__main__': unittest.main()
