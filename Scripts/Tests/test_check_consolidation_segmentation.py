#!/usr/bin/env python3
# SPDX-License-Identifier: MIT
import json
import sys
import unittest
from pathlib import Path

sys.path.insert(0, str(Path(__file__).resolve().parents[1]))
import check_consolidation_segmentation as gate


class MedicalSegmentationBoundaryTests(unittest.TestCase):
    def test_current_candidate(self):
        self.assertEqual(gate.evaluate(gate.ROOT), [])

    def test_prior_source_and_checks_are_preserved(self):
        for path in ['Sources/VoxeliaMedical/MedicalReformatPlan.swift', 'Scripts/lint.sh',
                     'Scripts/check_consolidation_volume_clipping_alignment.py']:
            self.assertTrue(gate.inventory_errors(gate.ALLOWED | {path}))

    def test_admission_and_core_delegation_cannot_disappear(self):
        source = (gate.ROOT/gate.SOURCE).read_text()
        self.assertEqual(gate.source_errors(source), [])
        for token in ['sourceFieldIdentity == other.sourceFieldIdentity',
                      'coordinateSpaceIdentity == other.coordinateSpaceIdentity', 'convention == other.convention',
                      'mask.geometry == geometry', 'assessment.geometry == geometry',
                      'outside.selectedVoxelCount == 0', 'operation: .subtract',
                      'return .unassessed', 'try reference.validate(queryReference)',
                      'try reference.validate(segment.reference)', 'segments.count <= maximumSegments',
                      'count.partialValue <= maximumRetainedMaskBytes', 'voxelVolume.isFinite',
                      'encoder.append(provenanceIdentity.digest)', 'encoder.append(assessment.fieldIdentity)',
                      'encoder.append(mask.fieldIdentity)', 'encoder.append(direction.rawValue)',
                      'identifiers.insert(segment.identifier).inserted']:
            with self.subTest(token=token):
                self.assertNotEqual(source.replace(token, 'bypass'), source)
                self.assertTrue(gate.source_errors(source.replace(token, 'bypass')))

    def test_pixel_math_and_foreign_dependencies_are_rejected(self):
        source = (gate.ROOT/gate.SOURCE).read_text()
        for addition in ['import Metal', 'import DICOMAdapter', 'import OneRender',
                         'let copied = [UInt8]()', 'public let source: MedicalReformatSource']:
            self.assertTrue(gate.source_errors(source + '\n' + addition))

    def test_exact_pin_and_graph_are_required(self):
        before = gate.command(gate.ROOT, 'git', 'show', gate.BASE + ':Package.swift').stdout
        current = (gate.ROOT/'Package.swift').read_text()
        self.assertEqual(gate.manifest_errors(before, current), [])
        self.assertTrue(gate.manifest_errors(before, current.replace(gate.CORE, 'main')))
        prior = json.loads(gate.command(gate.ROOT, 'git', 'show', gate.BASE + ':Package.resolved').stdout)
        lock = json.loads((gate.ROOT/'Package.resolved').read_text())
        self.assertEqual(gate.lock_errors(prior, lock), [])
        lock['pins'].append(dict(lock['pins'][0], identity='unrelated'))
        self.assertTrue(gate.lock_errors(prior, lock))

    def test_qualification_claims_remain_explicit(self):
        record = json.loads((gate.ROOT/gate.RECORD).read_text())
        self.assertEqual(gate.record_errors(record), [])
        for key in ['productAdopted', 'rendererAdded', 'samplerAdded', 'sourceParsingAdded',
                    'copiedLegacyCode', 'acceptanceClaim', 'releaseClaim']:
            self.assertTrue(gate.record_errors(dict(record, **{key: True})))
        self.assertTrue(gate.record_errors(dict(record, coreRevision='main')))


if __name__ == '__main__': unittest.main()
