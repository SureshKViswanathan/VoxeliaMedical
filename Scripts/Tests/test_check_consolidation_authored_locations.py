#!/usr/bin/env python3
# SPDX-License-Identifier: MIT
import json
from pathlib import Path
import re
import sys
import unittest
sys.path.insert(0, str(Path(__file__).resolve().parents[1]))
import check_consolidation_authored_locations as gate


class MedicalAuthoredLocationsGateTests(unittest.TestCase):
    def test_live_candidate(self):
        self.assertEqual(gate.evaluate(gate.ROOT), [])

    def test_prior_contracts_and_tests_are_immutable(self):
        for path in ['Sources/VoxeliaMedical/MedicalCenterline.swift',
                     'Sources/VoxeliaMedical/MedicalImageGeometry.swift',
                     'Sources/VoxeliaMedical/MedicalCenterlineExtraction.swift',
                     'Tests/VoxeliaMedicalTests/MedicalCenterlineDerivationTests.swift',
                     'Governance/CONSOLIDATION_CENTERLINE_DERIVATION.json',
                     'Scripts/check_consolidation_derivation.py']:
            self.assertTrue(gate.inventory_errors([path]))

    def test_no_broader_qualification_or_wrong_core_claim(self):
        record = json.loads((gate.ROOT/gate.RECORD).read_text())
        for key in gate.TRUE_CLAIMS + gate.FALSE_CLAIMS:
            self.assertTrue(gate.record_errors(dict(record, **{key: not record[key]})))
        self.assertTrue(gate.record_errors(dict(record, coreRevision='main')))

    def test_bound_source_and_test_hashes(self):
        record = json.loads((gate.ROOT/gate.RECORD).read_text())
        for path in gate.BOUND:
            data = (gate.ROOT/path).read_bytes(); expected = record['sourceSHA256'][path]
            self.assertEqual(gate.digest_errors(path, data, expected), [])
            self.assertTrue(gate.digest_errors(path, data + b'changed', expected))

    def test_no_renderer_or_local_sampling(self):
        source = (gate.ROOT/next(iter(gate.SOURCES))).read_text()
        for addition in ['import DICOMAdapter', 'import OneRender', 'import Metal', 'import SwiftUI',
                         'sampler.sample(atWorldPoint: point)', 'volume.calibratedValue(x: 0)', 'let decoder = JSONDecoder()', 'struct Archive: Codable {}']:
            self.assertTrue(gate.source_errors(source + '\n' + addition))

    def test_spatial_admission_limits_and_shared_containment(self):
        source = (gate.ROOT/next(iter(gate.SOURCES))).read_text()
        self.assertEqual(gate.admission_errors(source), [])
        compact = re.sub(r'\s+', '', re.sub(r'/\*.*?\*/|//[^\n]*', '', source, flags=re.S))
        for token in gate.REQUIRED:
            with self.subTest(token=token):
                fragment = re.sub(r'\s+', '', token)
                self.assertIn(fragment, compact)
                self.assertTrue(gate.admission_errors(compact.replace(fragment, 'MUTATED') + '\n/*' + token + '*/'))


if __name__ == '__main__': unittest.main()
