# SPDX-License-Identifier: MIT
import json
from pathlib import Path
import sys
import unittest
sys.path.insert(0, str(Path(__file__).resolve().parents[1]))
import check_image_frame_distance_uncertainty as check


class TotalDistanceCheckTests(unittest.TestCase):
    def test_inventory_preserves_existing_api_and_graph(self):
        self.assertEqual(check.inventory_errors(check.ALLOWED), [])
        for path in ['Sources/VoxeliaMedical/MedicalImageFrameGeometry.swift', 'Package.swift',
                     'Sources/VoxeliaMedical/MedicalMeasurements.swift']:
            self.assertTrue(check.inventory_errors(check.ALLOWED | {path}))

    def test_required_contracts_and_boundary(self):
        source = (check.ROOT / check.SOURCE).read_text()
        self.assertEqual(check.contract_errors(source), [])
        for token in check.REQUIRED:
            self.assertTrue(check.contract_errors(source.replace(token, 'MUTATED')))
        for forbidden in ['import DICOMAdapter', 'polylineLength(', '.squareRoot(', 'try! operation()']:
            self.assertTrue(check.contract_errors(source + forbidden))

    def test_historical_repairs_are_only_explicit_annotations(self):
        before = 'prefix\nwithUnsafeCurrentTask { $0?.cancel() }\nsuffix'
        after = before.replace('withUnsafeCurrentTask { $0?.cancel() }',
                               'unsafe withUnsafeCurrentTask { unsafe $0?.cancel() }')
        self.assertEqual(check.repair_errors(before, after), [])
        self.assertTrue(check.repair_errors(before, after.replace('suffix', 'changed')))
        self.assertTrue(check.repair_errors(before, before))

    def test_claims_and_seal_scope_cannot_expand(self):
        record = json.loads((check.ROOT / check.RECORD).read_text())
        self.assertEqual(check.record_errors(record), [])
        for key in ['baseCommit', 'sourceSHA256', 'verifiedCoreCommit', 'preservesExistingDistance',
                    'retainsExplicitTotalUncertainty', 'strictMemorySafetyAnnotationOnly',
                    'acceptanceClaim', 'releaseClaim', 'productAdopted']:
            self.assertTrue(check.record_errors(dict(record, **{key: None})))


if __name__ == '__main__':
    unittest.main()
