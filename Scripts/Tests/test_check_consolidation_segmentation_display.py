#!/usr/bin/env python3
# SPDX-License-Identifier: MIT
import json
from pathlib import Path
import sys
import unittest
sys.path.insert(0, str(Path(__file__).resolve().parents[1]))
import check_consolidation_segmentation_display as gate


class SegmentationDisplayGateTests(unittest.TestCase):
    def test_live(self):
        self.assertEqual(gate.evaluate(gate.ROOT), [])

    def test_source_budget_union_mutations(self):
        source = (gate.ROOT / gate.SOURCE).read_text()
        self.assertEqual(gate.source_errors(source), [])
        for old, new in [
            ('try segmentation.reference.validate(reference)', '()'),
            ('selected.insert(appearance.identifier).inserted', 'true'),
            ('selected.formUnion(visibility.identifiers)', '()'),
            ('indices.count == selected.count', 'true'),
            ('!fieldCount.overflow, !packed.overflow, packed.partialValue <= maximumPackedBytes', 'true'),
            ('visibilityIndices.count > 2 ? 2 : (needsUnion ? 1 : 0)', '0'),
            ('!working.overflow, working.partialValue <= maximumWorkingBytes', 'true'),
            ('operation: .union', 'operation: .intersection'),
            ('invertsVisibility: visibility.isOutside', 'invertsVisibility: false'),
            ('visibleOutsideMask: visibility.isOutside', 'visibleOutsideMask: false'),
            ('workingMaskBytes = working.partialValue', 'workingMaskBytes = 0'),
            ('assessedVoxelCount = segment.assessedVoxelCount', 'assessedVoxelCount = 0')]:
            with self.subTest(token=old):
                self.assertIn(old, source)
                self.assertTrue(gate.source_errors(source.replace(old, new, 1)))

    def test_plane_delegation_mutations(self):
        source = (gate.ROOT / gate.PLANE).read_text()
        self.assertEqual(gate.plane_errors(source), [])
        for token in ['sourceFieldIdentity: reformat.request.field.fieldIdentity',
                      'coordinateSpaceIdentity: reformat.prescription.coordinateSpaceIdentity',
                      'convention: reformat.prescription.convention',
                      'MedicalSegmentationDisplayPlan(segmentation: segmentation, reference: reference',
                      'selection: display.masking', 'workingMaskBytes = display.workingMaskBytes',
                      'visibility: isolatedSegment.map { .inside([$0]) } ?? .all']:
            self.assertIn(token, source)
            self.assertTrue(gate.plane_errors(source.replace(token, 'bypass', 1)))
        self.assertTrue(gate.plane_errors(source.replace('reduction = .all', 'reduction = .any', 1)))

    def test_owner_history_and_scope(self):
        for path in ['Sources/VoxeliaMedical/MedicalSegmentation.swift',
                     'Tests/VoxeliaMedicalTests/MedicalSegmentationPlanePlanTests.swift',
                     'Scripts/check_consolidation_segmentation_plane.py']:
            self.assertTrue(gate.inventory_errors([path]))
        record = json.loads((gate.ROOT / gate.RECORD).read_text())
        for key in ['copiedLegacyCode', 'rendererAdded', 'samplerAdded', 'sourceParsingAdded',
                    'acceptanceClaim', 'releaseClaim', 'productAdopted']:
            self.assertTrue(gate.record_errors(dict(record, **{key: True})))

    def test_core_pin_and_domain_boundary(self):
        old = gate.command(gate.ROOT, 'git', 'show', gate.BASE + ':Package.swift').stdout
        new = (gate.ROOT / 'Package.swift').read_text()
        self.assertEqual(gate.manifest_errors(old, new), [])
        self.assertTrue(gate.manifest_errors(old, new.replace(gate.CORE, gate.PREVIOUS_CORE)))
        source = (gate.ROOT / gate.SOURCE).read_text()
        for token in ['import DICOMAdapter', 'import Metal', 'import OneRender', 'let bits: [UInt8] = []']:
            self.assertTrue(gate.source_errors(source + '\n' + token))


if __name__ == '__main__': unittest.main()
