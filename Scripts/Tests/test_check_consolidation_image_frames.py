#!/usr/bin/env python3
# SPDX-License-Identifier: MIT
import json
from pathlib import Path
import sys
import unittest
sys.path.insert(0, str(Path(__file__).resolve().parents[1]))
import check_consolidation_image_frames as gate
class ImageFramesTests(unittest.TestCase):
    def test_live_contract(self): self.assertEqual(gate.evaluate(gate.ROOT), [])
    def test_scope_and_exact_dependency(self):
        self.assertTrue(gate.inventory_errors(['Sources/VoxeliaMedical/NewBackend.swift']))
        before = gate.command(gate.ROOT, 'git', 'show', gate.BASE + ':Package.swift').stdout
        self.assertTrue(gate.manifest_errors(before, (gate.ROOT / 'Package.swift').read_text() + '\nextra'))
    def test_no_qualification_claims(self):
        record = json.loads((gate.ROOT / gate.RECORD).read_text())
        for key in ['sourceCopiedFromLegacy', 'rendererAdded', 'activeSelectionMade', 'acceptanceClaim', 'releaseClaim', 'liveProductAdoptionClaim']:
            self.assertTrue(gate.record_errors(dict(record, **{key: True})))
    def test_original_frame_binding_and_shared_sampling(self):
        source = (gate.ROOT / 'Sources/VoxeliaMedical/MedicalImageFrame.swift').read_text()
        self.assertTrue(gate.source_errors(source.replace('source.frame.contentIdentity == viewport.sourceFrameIdentity', 'true')))
        self.assertTrue(gate.source_errors(source.replace('firstOffset: 0, lastOffset: 0, sampleCount: 1', 'firstOffset: -1, lastOffset: 1, sampleCount: 3')))
        self.assertTrue(gate.source_errors(source + '\nimport DICOMAdapter\n'))
if __name__ == '__main__': unittest.main()
