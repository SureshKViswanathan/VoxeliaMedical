#!/usr/bin/env python3
# SPDX-License-Identifier: MIT
import json
import sys
import unittest
from pathlib import Path
sys.path.insert(0, str(Path(__file__).resolve().parents[1]))
import check_consolidation_navigation as gate


class NavigationBoundaryTests(unittest.TestCase):
    def test_current_source(self):
        self.assertEqual(gate.evaluate(gate.ROOT), [])

    def test_existing_graph_and_source_are_frozen(self):
        for path in ['Package.swift', 'Package.resolved', 'Sources/VoxeliaMedical/MedicalReformatPlan.swift']:
            self.assertTrue(gate.inventory_errors(gate.ALLOWED | {path}))

    def test_core_geometry_and_source_validation_remain_required(self):
        source = (gate.ROOT/gate.SOURCE).read_text().split('extension MedicalImageGeometry')[-1]
        self.assertEqual(gate.source_errors(source), [])
        for token in ['projection.sampleCenters', 'projection.projectedToWorld.transform(center)',
                      'try validate(location)', 'try project(location, onto: prescription)',
                      'try centerPlaneLocation(at: projected.pixel, in: prescription)']:
            self.assertTrue(gate.source_errors(source.replace(token, 'bypass')))
        self.assertTrue(gate.source_errors(source + '\nimport Metal\n'))

    def test_qualification_and_owner_revision_are_explicit(self):
        record = json.loads((gate.ROOT/gate.RECORD).read_text())
        for key in ['productAdopted', 'samplerAdded', 'acceptanceClaim', 'releaseClaim']:
            self.assertTrue(gate.record_errors(dict(record, **{key: True})))
        self.assertTrue(gate.record_errors(dict(record, coreRevision='main')))


if __name__ == '__main__': unittest.main()
