#!/usr/bin/env python3
# SPDX-License-Identifier: MIT
import json
import sys
import unittest
from pathlib import Path
sys.path.insert(0, str(Path(__file__).resolve().parents[1]))
import check_consolidation_angle as gate


class AngleBoundaryTests(unittest.TestCase):
    def test_current_source(self):
        self.assertEqual(gate.evaluate(gate.ROOT), [])

    def test_prior_semantics_remain_frozen(self):
        for path in ['Sources/VoxeliaMedical/MedicalReformatPlan.swift',
                     'Scripts/check_consolidation_full_depth.py']:
            self.assertTrue(gate.inventory_errors(gate.ALLOWED | {path}))

    def test_numeric_delegation_and_source_validation_are_required(self):
        source = (gate.ROOT/gate.SOURCE).read_text()
        for token in ['first.angleRadians(to: second)', 'standardUncertainty: standardUncertaintyDegrees', '.degree']:
            self.assertTrue(gate.source_errors(source.replace(token, 'bypass')))
        for path in gate.GEOMETRIES:
            source = (gate.ROOT/path).read_text().split('extension MedicalImage')[-1]
            for token in ['try validate(start)', 'try validate(vertex)', 'try validate(end)']:
                self.assertTrue(gate.geometry_errors(source.replace(token, 'bypass'), 'Frame' in path))

    def test_qualification_and_owner_revision_are_explicit(self):
        record = json.loads((gate.ROOT/gate.RECORD).read_text())
        for key in ['productAdopted', 'samplerAdded', 'acceptanceClaim', 'releaseClaim']:
            self.assertTrue(gate.record_errors(dict(record, **{key: True})))
        self.assertTrue(gate.record_errors(dict(record, coreRevision='main')))


if __name__ == '__main__': unittest.main()
