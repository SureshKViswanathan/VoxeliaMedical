#!/usr/bin/env python3
# SPDX-License-Identifier: MIT
import json
import sys
import unittest
from pathlib import Path
sys.path.insert(0, str(Path(__file__).resolve().parents[1]))
import check_consolidation_plane_statistics as gate

class MedicalPlaneStatisticsBoundaryTests(unittest.TestCase):
    def sources(self):
        return (gate.ROOT/gate.SOURCE).read_text(), (gate.ROOT/gate.SUMMARY).read_text()

    def test_current_candidate(self):
        self.assertEqual(gate.evaluate(gate.ROOT), [])

    def test_preserved_source(self):
        for path in ['Sources/VoxeliaMedical/MedicalReformatPlan.swift', 'Scripts/lint.sh',
                     'Scripts/check_consolidation_volume_statistics.py']:
            self.assertTrue(gate.inventory_errors(gate.ALLOWED | {path}))

    def test_applicability_and_delegation(self):
        source, region = self.sources()
        for token in ['MedicalSegmentationReference(source: source).validate(reference)',
                      'slab.mode == .slice, slab.thicknessMM == 0',
                      'valueDomain == source.valuePipeline.outputDomain',
                      'geometryIdentity: source.geometry.contentIdentity',
                      'region.grid == source.nativeGrid', 'values: .pipeline(source.valuePipeline)',
                      'interpolation: .nearest', 'ScalarPlaneStatistics.preflight(request, budget: budget)',
                      'ScalarPlaneStatistics.execute(request, budget: budget)',
                      'encoder.append(region.contentIdentity)', 'encoder.append(request.contentIdentity)',
                      'encoder.append(sampling.rawValue)', 'try Task.checkCancellation()']:
            with self.subTest(token=token):
                self.assertIn(token, source)
                self.assertTrue(gate.source_errors(source.replace(token, '/* ' + token + ' */'), region))
        for token in ['source.coordinateSpaceIdentity == prescription.coordinateSpaceIdentity',
                      'source.convention == prescription.convention', 'metric: source.geometry.pixelSpacing',
                      'reference.append(to: &encoder)', 'encoder.append(shape.contentIdentity)',
                      'guard let metric else', 'metric.rowMillimetres > 0, metric.columnMillimetres > 0',
                      'standardUncertainty: standardUncertaintySquareMM', 'calibration: metric.calibration']:
            with self.subTest(token=token):
                self.assertIn(token, region)
                self.assertTrue(gate.source_errors(source, region.replace(token, '/* ' + token + ' */')))

    def test_no_renderer_sampler_or_inferred_metric(self):
        source, region = self.sources()
        for addition in ['import Metal', 'import DICOMAdapter', 'import OneRender',
                         'a.sampleVoxel()', 'for y in 0..<3 {}', 'try! method()',
                         'let area = displayPixelAspectRatio', 'func area(standardUncertaintySquareMM: Double = 0) {}']:
            self.assertTrue(gate.source_errors(source + '\n' + addition, region))
            self.assertTrue(gate.source_errors(source, region + '\n' + addition))

    def test_exact_graph(self):
        before = gate.command(gate.ROOT, 'git', 'show', gate.BASE + ':Package.swift').stdout
        current = (gate.ROOT/'Package.swift').read_text()
        self.assertEqual(gate.manifest_errors(before, current), [])
        self.assertTrue(gate.manifest_errors(before, current.replace(gate.CORE, 'main')))
        prior = json.loads(gate.command(gate.ROOT, 'git', 'show', gate.BASE + ':Package.resolved').stdout)
        lock = json.loads((gate.ROOT/'Package.resolved').read_text())
        self.assertEqual(gate.lock_errors(prior, lock), [])
        lock['pins'].append(dict(lock['pins'][0], identity='unrelated'))
        self.assertTrue(gate.lock_errors(prior, lock))

    def test_no_qualification_claim(self):
        record = json.loads((gate.ROOT/gate.RECORD).read_text())
        for key in ['productAdopted','rendererAdded','samplerAdded','sourceParsingAdded','copiedLegacyCode','acceptanceClaim','releaseClaim']:
            self.assertTrue(gate.record_errors(dict(record, **{key: True})))
        self.assertTrue(gate.record_errors(dict(record, coreRevision='main')))

if __name__ == '__main__': unittest.main()
