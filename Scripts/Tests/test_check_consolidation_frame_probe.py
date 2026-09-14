#!/usr/bin/env python3
# SPDX-License-Identifier: MIT
import json
from pathlib import Path
import sys
import unittest
sys.path.insert(0, str(Path(__file__).resolve().parents[1]))
import check_consolidation_frame_probe as gate

class FrameProbeTests(unittest.TestCase):
    def test_live_contract(self): self.assertEqual(gate.evaluate(gate.ROOT), [])
    def test_scope_and_claims(self):
        self.assertTrue(gate.inventory_errors(['Sources/VoxeliaMedical/NewBackend.swift']))
        record = json.loads((gate.ROOT / gate.RECORD).read_text())
        for key in ['sourceCopiedFromLegacy', 'inputProfileExpanded', 'rendererAdded', 'samplingImplemented',
                    'acceptanceClaim', 'releaseClaim', 'liveProductAdoptionClaim']:
            self.assertTrue(gate.record_errors(dict(record, **{key: True})))
    def test_bound_location_and_results(self):
        source = (gate.ROOT/'Sources/VoxeliaMedical/MedicalImageFrameProbe.swift').read_text()
        for token in ['source.geometry.location(at: location.pixel) == location',
                      'calibrated.requestIdentity == calibratedRequest.contentIdentity',
                      'stored.samples.count == 1, calibrated.samples.count == 1']:
            self.assertTrue(gate.source_errors(source.replace(token, 'true')))
    def test_shared_sampling_and_no_renderer(self):
        source = (gate.ROOT/'Sources/VoxeliaMedical/MedicalImageFrameProbe.swift').read_text()
        self.assertTrue(gate.source_errors(source.replace('interpolation: .nearest', 'interpolation: .linear')))
        self.assertTrue(gate.source_errors(source + '\nimport DICOMAdapter\n'))

if __name__ == '__main__': unittest.main()
