# SPDX-License-Identifier: MIT
import json
from pathlib import Path
import sys
import unittest
sys.path.insert(0, str(Path(__file__).resolve().parents[1]))
import check_mixed_overlay as gate


class MixedOverlayCheckTests(unittest.TestCase):
    def test_inventory(self):
        self.assertEqual(gate.inventory_errors(gate.ALLOWED), [])
        for path in ['Sources/VoxeliaMedical/MedicalFractionalSegmentation.swift',
                     'Scripts/check_fractional_segmentation.py']:
            self.assertTrue(gate.inventory_errors(gate.ALLOWED | {path}))

    def test_exact_pin_adoption(self):
        before = 'revision: "' + gate.OLD_CORE + '"'
        after = before.replace(gate.OLD_CORE, gate.CORE)
        self.assertEqual(gate.pin_errors(before, after), [])
        for changed in [before, after + '\n// unrelated', after.replace(gate.CORE, 'main')]:
            self.assertTrue(gate.pin_errors(before, changed))

    def test_contract(self):
        source = (gate.ROOT / gate.SOURCE).read_text()
        self.assertEqual(gate.contract_errors(source), [])
        for token in ["try binaryData.reference.validate(reference)","try fractionalSegmentation.reference.validate(reference)","appearances.count <= maximumSelectedSegments","binaryData.selectedIdentifiers.isDisjoint(with: fractionalIDs)","visibility.identifiers.isSubset(of: binaryData.selectedIdentifiers)","selected.insert(appearance.identifier).inserted","selected.union(visibility.identifiers).count <= maximumSelectedSegments","binaryBytes <= maximumRetainedPayloadBytes","maximumRetainedPayloadBytes: maximumRetainedPayloadBytes - binaryBytes","entries.append(.maskAppearance(binaryAppearances.count))","entries.append(.scalarLayer(fractionalAppearances.count))","encoder.append(binary.contentIdentity)","encoder.append(fractional.contentIdentity)","encoder.append(order.contentIdentity)","scalarOverlays: fractional.overlays(for: reformat)","scalarOverlays: fractional.overlays(for: cpr)","try Task.checkCancellation()"]:
            self.assertTrue(gate.contract_errors(source.replace(token, 'true')))
        self.assertTrue(gate.contract_errors(source + '\nimport Metal'))

    def test_claims(self):
        record = json.loads((gate.ROOT / gate.RECORD).read_text())
        self.assertEqual(gate.record_errors(record), [])
        for key in ['baseCommit', 'coreOwnsRendering', 'verifiedCoreCommit', 'acceptanceClaim', 'releaseClaim']:
            changed = dict(record)
            changed[key] = None
            self.assertTrue(gate.record_errors(changed))
