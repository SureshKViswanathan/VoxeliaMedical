#!/usr/bin/env python3
# SPDX-License-Identifier: MIT
import json
import sys
import unittest
from pathlib import Path

sys.path.insert(0, str(Path(__file__).resolve().parents[1]))
import check_consolidation_reference_planes as gate


class MedicalReferenceBoundaryTests(unittest.TestCase):
    def setUp(self):
        self.source = (gate.ROOT / gate.SOURCE).read_text()

    def test_core_geometry_and_medical_applicability_are_required(self):
        self.assertEqual(gate.source_errors(self.source), [])
        for token in ['source.field.requireSourceVolume()', 'MedicalPlanePrescription.radiologicalFrame(orientation,',
                      'ScalarVolumePlaneStack(geometry: original.geometry, frame: frame,',
                      'maximumSpacing: sampling.coreSpacing, maximumCounts: sampling.maximumCounts)',
                      'MedicalPlanePrescription(grid: geometry.grid(at: index),',
                      'coordinateSpaceIdentity: coordinateSpaceIdentity, convention: convention)']:
            with self.subTest(token=token):
                self.assertTrue(gate.source_errors(self.source.replace(token, 'removed')))

    def test_medical_does_not_reimplement_geometry_or_render(self):
        for code in ['import Metal', 'import DICOMAdapter', 'import OneRender', 'sin(angle)',
                     'max(columns, 1024)', 'ScalarGridSampling.execute(request)', 'AffineTransform3D(rowMajor: [])']:
            self.assertTrue(gate.source_errors(self.source + '\n' + code))

    def test_identity_binds_every_source_and_convention_component(self):
        for token in ['sourceFieldIdentity', 'geometry.contentIdentity', 'coordinateSpaceIdentity.digest',
                      'convention.identifier.rawValue', 'convention.positiveX.rawValue',
                      'convention.positiveY.rawValue', 'convention.positiveZ.rawValue', 'orientation.rawValue']:
            self.assertTrue(gate.source_errors(self.source.replace('encoder.append(' + token + ')', 'removed')))

    def test_existing_radiological_reformat_only_extracts_its_frame(self):
        before = gate.command(gate.ROOT, 'git', 'show', gate.BASE + ':' + gate.REFORMAT).stdout
        after = (gate.ROOT / gate.REFORMAT).read_text()
        self.assertEqual(gate.reformat_errors(before, after), [])
        for changed in [after.replace('(.left, .inferior, .posterior)', '(.left, .superior, .anterior)'),
                        after.replace('maximumSamples > 0', 'true'), after + '\nimport Metal']:
            self.assertTrue(gate.reformat_errors(before, changed))

    def test_exact_core_dependency_only(self):
        before = 'revision: "' + gate.PREVIOUS_CORE + '"'
        after = 'revision: "' + gate.CORE + '"'
        self.assertEqual(gate.manifest_errors(before, after), [])
        self.assertTrue(gate.manifest_errors(before, after + '\notherDependency'))
        lock = {'version': 3, 'pins': [{'identity': 'voxeliacore', 'location': 'original',
                                      'state': {'revision': gate.PREVIOUS_CORE}}]}
        updated = json.loads(json.dumps(lock)); updated['pins'][0]['state'] = {'revision': gate.CORE}
        self.assertEqual(gate.lock_errors(lock, updated), [])
        updated['pins'][0]['location'] = 'other'
        self.assertTrue(gate.lock_errors(lock, updated))

    def test_scope_does_not_claim_selection_or_cutover(self):
        record = json.loads((gate.ROOT / gate.RECORD).read_text())
        self.assertEqual(gate.record_errors(record), [])
        for key in ['sourceCopiedFromLegacy', 'activeSelectionMade', 'acceptanceClaim', 'releaseClaim', 'liveProductAdoptionClaim']:
            self.assertTrue(gate.record_errors(dict(record, **{key: True})))


if __name__ == '__main__': unittest.main()
