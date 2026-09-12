#!/usr/bin/env python3
# SPDX-License-Identifier: MIT
import json
from pathlib import Path
import sys
import unittest

sys.path.insert(0, str(Path(__file__).resolve().parents[1]))
import check_consolidation_derivation as gate


class MedicalDerivationGateTests(unittest.TestCase):
    def test_live_candidate(self):
        self.assertEqual(gate.evaluate(gate.ROOT), [])

    def test_prior_contracts_tests_and_graph_remain_protected(self):
        for path in ['Sources/VoxeliaMedical/MedicalCPRPlan.swift',
                     'Tests/VoxeliaMedicalTests/MedicalCPRTests.swift',
                     'Governance/CONSOLIDATION_CPR.json', 'Scripts/check_consolidation_cpr.py']:
            with self.subTest(path=path): self.assertTrue(gate.inventory_errors([path]))

    def test_qualification_claims_are_exact(self):
        record = json.loads((gate.ROOT/gate.RECORD).read_text())
        for key in gate.TRUE_CLAIMS + gate.FALSE_CLAIMS:
            with self.subTest(key=key): self.assertTrue(gate.record_errors(dict(record, **{key: not record[key]})))
        self.assertTrue(gate.record_errors(dict(record, coreRevision='main')))
        self.assertTrue(gate.record_errors(dict(record, sourceSHA256={})))

    def test_each_reviewed_source_and_test_is_bound(self):
        record = json.loads((gate.ROOT/gate.RECORD).read_text())
        for path in gate.BOUND:
            data = (gate.ROOT/path).read_bytes(); expected = record['sourceSHA256'][path]
            self.assertEqual(gate.digest_errors(path, data, expected), [])
            self.assertTrue(gate.digest_errors(path, data + b'\n', expected))

    def test_renderer_and_local_sampling_are_refused(self):
        for path in gate.SOURCES:
            source = (gate.ROOT/path).read_text()
            for addition in ['import DICOMAdapter', 'import OneRender', 'import Metal', 'import SwiftUI',
                             'sampler.sample(atWorldPoint: point)', 'volume.calibratedValue(x: 0)']:
                with self.subTest(path=path, addition=addition):
                    self.assertTrue(gate.source_errors(source + '\n' + addition))

    def test_source_derivation_and_identity_boundaries(self):
        source = (gate.ROOT/next(iter(gate.SOURCES))).read_text()
        self.assertEqual(gate.derivation_errors(source), [])
        for token, replacement in [
            ('authored.sourceFieldIdentity == source.field.fieldIdentity', 'true'),
            ('authored.coordinateSpaceIdentity == source.coordinateSpaceIdentity', 'true'),
            ('authored.convention == source.convention', 'true'),
            ('cornerCuttingPasses: cornerCuttingPasses', 'cornerCuttingPasses: 0'),
            ('derived = authored', 'derived = other'),
            ('geometry.centerlineStationLocation(at: point)', 'unvalidated(point)'),
            ('encoder.append(authored.contentIdentity)', ''),
            ('encoder.append(UInt64(cornerCuttingPasses))', ''),
            ('encoder.append(derived.contentIdentity)', 'encoder.append(UInt64(maximumPointCount))'),
            ('try Task.checkCancellation()', ''),
        ]:
            with self.subTest(token=token):
                self.assertIn(token, source)
                self.assertTrue(gate.derivation_errors(source.replace(token, replacement)))

if __name__ == '__main__': unittest.main()
