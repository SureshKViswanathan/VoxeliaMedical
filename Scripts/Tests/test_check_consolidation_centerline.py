#!/usr/bin/env python3
# SPDX-License-Identifier: MIT
import json
from pathlib import Path
import sys
import unittest

sys.path.insert(0, str(Path(__file__).resolve().parents[1]))
import check_consolidation_centerline as gate


class MedicalCenterlineGateTests(unittest.TestCase):
    def test_live_candidate(self):
        self.assertEqual(gate.evaluate(gate.ROOT), [])

    def test_existing_contracts_and_tests_stay_protected(self):
        for path in ['Sources/VoxeliaMedical/MedicalReformatPlan.swift',
                     'Tests/VoxeliaMedicalTests/MedicalImageGeometryTests.swift',
                     'Governance/CONSOLIDATION_WORLD_NEAREST_BOUNDARY_ALIGNMENT.json',
                     'Scripts/check_consolidation_world_nearest_boundary_alignment.py']:
            with self.subTest(path=path):
                self.assertTrue(gate.inventory_errors([path]))

    def test_core_pin_is_exact(self):
        before = gate.command(gate.ROOT, 'git', 'show', gate.BASE + ':Package.swift').stdout
        after = (gate.ROOT / 'Package.swift').read_text()
        self.assertEqual(gate.manifest_errors(before, after), [])
        self.assertTrue(gate.manifest_errors(before, after.replace(gate.CORE, 'main')))
        self.assertTrue(gate.manifest_errors(before, after + '\n// unrelated change\n'))
        before = json.loads(gate.command(gate.ROOT, 'git', 'show', gate.BASE + ':Package.resolved').stdout)
        after = json.loads((gate.ROOT / 'Package.resolved').read_text())
        self.assertEqual(gate.lock_errors(before, after), [])
        after['pins'][0]['state']['revision'] = gate.PREVIOUS_CORE
        self.assertTrue(gate.lock_errors(before, after))

    def test_qualification_claims_remain_explicit(self):
        record = json.loads((gate.ROOT / gate.RECORD).read_text())
        for key, value in record.items():
            if isinstance(value, bool):
                with self.subTest(key=key):
                    self.assertTrue(gate.record_errors(dict(record, **{key: not value})))

    def test_no_renderer_or_local_sampler(self):
        source = (gate.ROOT / gate.SOURCE).read_text()
        for addition in ['import DICOMAdapter', 'import OneRender', 'import Metal',
                         'import SwiftUI', 'sampler.sample(atWorldPoint: point)', 'volume.calibratedValue(x: 0)']:
            with self.subTest(addition=addition):
                self.assertTrue(gate.source_errors(source + '\n' + addition))

    def test_geometry_bridge_cannot_rewrite_existing_contracts(self):
        path = 'Sources/VoxeliaMedical/MedicalImageGeometry.swift'
        before = gate.command(gate.ROOT, 'git', 'show', gate.BASE + ':' + path).stdout
        after = (gate.ROOT / path).read_text()
        self.assertEqual([], gate.bridge_errors(before, after))
        self.assertTrue(gate.bridge_errors(before, after.replace('try validate(location)', 'try other(location)', 1)))
        self.assertTrue(gate.bridge_errors(before, after.replace('try validate(location)', 'try other(location)')))



if __name__ == '__main__':
    unittest.main()
