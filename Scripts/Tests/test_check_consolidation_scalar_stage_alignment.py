#!/usr/bin/env python3
# SPDX-License-Identifier: MIT
import copy
import sys
import unittest
from pathlib import Path

sys.path.insert(0, str(Path(__file__).resolve().parents[1]))
from check_consolidation_scalar_stage_alignment import CORE, PREVIOUS_CORE, lock_errors, manifest_errors


class AlignmentTests(unittest.TestCase):
    def test_only_core_manifest_revision_can_change(self):
        before = 'url: "core", revision: "' + PREVIOUS_CORE + '"'
        after = before.replace(PREVIOUS_CORE, CORE)
        self.assertEqual(manifest_errors(before, after), [])
        self.assertTrue(manifest_errors(before, after + '\n.package(path: "../legacy")'))
        self.assertTrue(manifest_errors(before, before))

    def test_lock_rejects_other_dependency_or_core_changes(self):
        before = {"version": 3, "pins": [
            {"identity": "voxeliacore", "location": "remote", "state": {"revision": PREVIOUS_CORE}},
            {"identity": "codec", "state": {"revision": "fixed"}},
        ]}
        after = copy.deepcopy(before)
        after["pins"][0]["state"] = {"revision": CORE}
        self.assertEqual(lock_errors(copy.deepcopy(before), after), [])
        after["pins"][1]["state"]["revision"] = "changed"
        self.assertTrue(lock_errors(copy.deepcopy(before), after))
        after = copy.deepcopy(before)
        self.assertTrue(lock_errors(copy.deepcopy(before), after))


if __name__ == "__main__":
    unittest.main()
