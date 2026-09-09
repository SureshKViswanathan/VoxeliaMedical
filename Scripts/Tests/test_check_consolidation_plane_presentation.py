#!/usr/bin/env python3
# SPDX-License-Identifier: MIT
import sys
import os
import subprocess
import unittest
from pathlib import Path
ROOT = Path(__file__).resolve().parents[2]
sys.path.insert(0, str(ROOT/'Scripts'))
import check_consolidation_plane_presentation as gate


class PlanePresentationGateTests(unittest.TestCase):
    def test_direct_replay_does_not_depend_on_inherited_bytecode_setting(self):
        environment = os.environ.copy()
        environment.pop('PYTHONDONTWRITEBYTECODE', None)
        result = subprocess.run(
            [sys.executable, str(ROOT/'Scripts/check_consolidation_plane_presentation.py'), 'conformance'],
            cwd=ROOT, env=environment, capture_output=True, text=True, timeout=120)
        self.assertEqual(result.returncode, 0, result.stdout + result.stderr)

    def test_source_and_its_binding_guards(self):
        source = (ROOT/gate.SOURCE).read_text()
        self.assertEqual(gate.source_errors(source), [])
        for before, after in [
                ('values.contentIdentity == valuePipelineIdentity', 'true'),
                ('plan.request.field.fieldIdentity == sourceFieldIdentity', 'true'),
                ('plan.outputValueDomain == inputValueDomain', 'true'),
                ('plan.request.interpolation == .nearest', 'plan.request.interpolation == .linear'),
                ('plan.request.depth.sampleCount == 1', 'plan.request.depth.sampleCount > 0'),
                ('pipeline.outputRange == .normalized', 'true')]:
            with self.subTest(before=before):
                self.assertIn(before, source)
                self.assertTrue(gate.source_errors(source.replace(before, after)))

    def test_source_owner_edges_and_execution_remain_outside_medical(self):
        source = (ROOT/gate.SOURCE).read_text()
        for extra in ['import DICOMAdapter', 'import VoxeliaMetal', 'let run = ScalarGridSampling.execute',
                      'let buffer: MTLBuffer', 'let value = storedInteger(0)']:
            self.assertTrue(gate.source_errors(source+'\n'+extra))
        self.assertEqual(gate.source_errors(source+'\n// DICOM and MTLBuffer remain elsewhere.\n'), [])

    def test_historical_sources_cannot_enter_current_change_scope(self):
        for path in ['Package.swift', 'Package.resolved',
                     'Sources/VoxeliaMedical/MedicalReformatPlan.swift',
                     'Sources/VoxeliaMedical/MedicalPresentationPresets.swift',
                     'Tests/VoxeliaMedicalTests/MedicalReformatPlanTests.swift']:
            self.assertNotIn(path, gate.ALLOWED)
        self.assertEqual(gate.evaluate(ROOT), [])


if __name__ == '__main__': unittest.main()
