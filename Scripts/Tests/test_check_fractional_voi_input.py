# SPDX-License-Identifier: MIT
import json
from pathlib import Path
import sys
import tempfile
import unittest
sys.path.insert(0, str(Path(__file__).resolve().parents[1]))
import check_fractional_voi_input as check


class FractionalVOIInputCheckTests(unittest.TestCase):
    def test_inventory_preserves_other_sources_and_history(self):
        self.assertEqual(check.inventory_errors(check.ALLOWED), [])
        for path in ['Package.swift', 'Package.resolved', 'Sources/Other.swift',
                     'Scripts/check_plane_region_projection.py']:
            self.assertTrue(check.inventory_errors(check.ALLOWED | {path}))

    def test_claims_cannot_expand(self):
        record = json.loads((check.ROOT / check.RECORD).read_text())
        self.assertEqual(check.record_errors(record), [])
        for key in record:
            if key != 'notes':
                self.assertTrue(check.record_errors(dict(record, **{key: None})), key)

    def test_every_source_is_sealed(self):
        record = json.loads((check.ROOT / check.RECORD).read_text())
        self.assertEqual(check.source_errors(check.ROOT, record), [])
        for path in check.BOUND:
            changed = dict(record, sourceSHA256=dict(record['sourceSHA256'], **{path: '0' * 64}))
            self.assertEqual(check.source_errors(check.ROOT, changed), ['reviewed digest differs: ' + path])

    def test_missing_regular_file_is_not_accepted(self):
        with tempfile.TemporaryDirectory() as directory:
            with self.assertRaises(OSError):
                check.source_errors(Path(directory), {'sourceSHA256': {}})


if __name__ == '__main__':
    unittest.main()
