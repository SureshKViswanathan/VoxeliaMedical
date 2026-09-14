#!/usr/bin/env python3
# SPDX-License-Identifier: MIT
import json
from pathlib import Path
import subprocess
import sys
import unittest
sys.path.insert(0, str(Path(__file__).resolve().parents[1]))
import check_consolidation_frame_intersection as gate


class FrameIntersectionGateTests(unittest.TestCase):
    def test_live_contract(self):
        self.assertEqual(gate.evaluate(gate.ROOT), [])

    def test_existing_sources_and_domain_policies_are_frozen(self):
        for path in ['Sources/VoxeliaMedical/MedicalImageFrame.swift', 'Sources/VoxeliaMedical/Presets.swift',
                     'Scripts/check_consolidation_frame_probe.py', 'Sources/VoxeliaMedical/Renderer.swift']:
            self.assertTrue(gate.inventory_errors([path]))
        record = json.loads((gate.ROOT/gate.RECORD).read_text())
        for key in ['sourceCopiedFromLegacy', 'rendererAdded', 'samplingImplemented', 'intersectionKernelImplemented',
                    'inputProfileExpanded', 'acceptanceClaim', 'releaseClaim', 'liveProductAdoptionClaim']:
            self.assertTrue(gate.record_errors(dict(record, **{key: True})))

    def test_source_binding_and_generic_execution_are_required(self):
        source = (gate.ROOT/gate.SOURCE).read_text()
        self.assertEqual(gate.source_errors(source), [])
        for token in ['source.sourceFrameIdentity != target.sourceFrameIdentity',
                      'sourceSpace == targetSpace', 'sourcePlane.convention == targetPlane.convention',
                      'let sourceSpacing = source.pixelSpacing', 'let targetPlane = target.patientPlane',
                      'source.columns > 1', 'PlanarPatchIntersection.evaluate', 'geometry.location(at:',
                      'encoder.append(limits.minimumSineAngle)', 'sourceGeometryIdentity: source.contentIdentity']:
            with self.subTest(token=token):
                self.assertIn(token, source)
                self.assertTrue(gate.source_errors(source.replace(token, 'bypass', 1)))
        self.assertTrue(gate.source_errors(source + '\nimport DICOMAdapter\n'))

    def test_only_dimensions_and_exact_dependency_alignment_are_allowed(self):
        def before(path):
            return subprocess.check_output(['git', 'show', gate.BASE + ':' + path], cwd=gate.ROOT, text=True)
        manifest = (gate.ROOT/'Package.swift').read_text()
        self.assertEqual(gate.manifest_errors(before('Package.swift'), manifest), [])
        self.assertTrue(gate.manifest_errors(before('Package.swift'), manifest + '\n// graph mutation\n'))
        geometry = (gate.ROOT/gate.GEOMETRY).read_text()
        self.assertEqual(gate.geometry_errors(before(gate.GEOMETRY), geometry), [])
        self.assertTrue(gate.geometry_errors(before(gate.GEOMETRY), geometry.replace('grid.rows', 'grid.columns')))
        lock = json.loads((gate.ROOT/'Package.resolved').read_text())
        self.assertEqual(gate.lock_errors(json.loads(before('Package.resolved')), lock), [])
        lock['pins'][0]['state']['revision'] = gate.PREVIOUS_CORE
        self.assertTrue(gate.lock_errors(json.loads(before('Package.resolved')), lock))


if __name__ == '__main__': unittest.main()
