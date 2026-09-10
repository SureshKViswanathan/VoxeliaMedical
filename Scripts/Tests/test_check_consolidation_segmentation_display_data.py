#!/usr/bin/env python3
# SPDX-License-Identifier: MIT
import json
from pathlib import Path
import sys
import unittest
sys.path.insert(0, str(Path(__file__).resolve().parents[1]))
import check_consolidation_segmentation_display_data as gate


class PreparedDisplayDataGateTests(unittest.TestCase):
    def test_live(self):
        self.assertEqual(gate.evaluate(gate.ROOT), [])

    def test_reuse_invariants(self):
        source = (gate.ROOT / gate.SOURCE).read_text()
        for token in ['try data.reference.validate(reference)', 'selected == data.selectedIdentifiers',
                      'visibility.identifiers == data.visibilityIdentifiers', 'data: data.maskData',
                      'visibilityMaskIndex: data.visibilityIndex', 'maximumAppearanceCount: data.selectedIdentifiers.count',
                      'encoder.append(data.segmentationIdentity)', 'preparedData = data']:
            self.assertIn(token, source)
            self.assertTrue(gate.source_errors(source.replace(token, 'bypass', 1)))
        for token in ['.combining(', '.inverted(', 'RenderVolumeMaskData(', 'import DICOMAdapter']:
            self.assertTrue(gate.source_errors(source + '\n' + token))

    def test_preparation_identity_budget_and_source(self):
        source = (gate.ROOT / gate.DATA).read_text()
        for token in ['try segmentation.reference.validate(reference)', 'visibilitySegments.isSubset(of: selectedSegments)',
                      'indices.count == selectedSegments.count', '!fieldCount.overflow, !packed.overflow',
                      'packed.partialValue <= maximumPackedBytes', 'working.partialValue <= maximumWorkingBytes',
                      'operation: .union', 'derivedMaskBytes = needsUnion ? first.storage.count : 0',
                      'encoder.append(assessment.identifier.rawValue)', 'encoder.append(identifier.rawValue)']:
            self.assertIn(token, source)
            self.assertTrue(gate.data_errors(source.replace(token, 'bypass', 1)))

    def test_plane_revalidation(self):
        source = (gate.ROOT / gate.PLANE).read_text()
        for token in ['try display.preparedData.reference.validate(reference)',
                      'encoder.append(display.preparedData.segmentationIdentity)', 'selection: display.masking',
                      'try self.init(display: display, reformat: reformat, projection: projection)']:
            self.assertIn(token, source)
            self.assertTrue(gate.plane_errors(source.replace(token, 'bypass', 1)))
        self.assertTrue(gate.plane_errors(source.replace('reduction = .all', 'reduction = .any', 1)))

    def test_history_graph_and_scope(self):
        for path in ['Package.swift', 'Package.resolved', 'Sources/VoxeliaMedical/MedicalSegmentation.swift',
                     'Tests/VoxeliaMedicalTests/MedicalSegmentationDisplayPlanTests.swift',
                     'Scripts/check_consolidation_segmentation_display.py']:
            self.assertTrue(gate.inventory_errors([path]))
        record = json.loads((gate.ROOT / gate.RECORD).read_text())
        for key in ['copiedLegacyCode', 'rendererAdded', 'samplerAdded', 'sourceParsingAdded',
                    'acceptanceClaim', 'releaseClaim', 'productAdopted']:
            self.assertTrue(gate.record_errors(dict(record, **{key: True})))


if __name__ == '__main__': unittest.main()
