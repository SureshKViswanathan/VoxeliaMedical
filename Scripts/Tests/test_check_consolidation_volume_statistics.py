#!/usr/bin/env python3
# SPDX-License-Identifier: MIT
import json
import sys
import unittest
from pathlib import Path

sys.path.insert(0, str(Path(__file__).resolve().parents[1]))
import check_consolidation_volume_statistics as gate


class MedicalStatisticsBoundaryTests(unittest.TestCase):
    def sources(self):
        return (gate.ROOT/gate.SOURCE).read_text(), (gate.ROOT/gate.SUMMARY).read_text()

    def test_current_candidate(self):
        self.assertEqual(gate.evaluate(gate.ROOT), [])

    def test_other_source_and_checks_are_preserved(self):
        for path in ['Sources/VoxeliaMedical/MedicalReformatPlan.swift', 'Scripts/lint.sh',
                     'Scripts/check_consolidation_segmentation_generation.py']:
            self.assertTrue(gate.inventory_errors(gate.ALLOWED | {path}))

    def test_applicability_and_delegation_cannot_be_replaced_with_comments(self):
        source, summary = self.sources()
        for token in ['valueDomain == source.valuePipeline.outputDomain',
                      'reference.validate(segment.reference)', 'values: .pipeline(source.valuePipeline)',
                      'mask: segment?.mask', 'assessedVoxelCount = segment?.assessedVoxelCount',
                      'ScalarVolumeStatistics.preflight(request, budget: budget)',
                      'ScalarVolumeStatistics.execute(request, budget: budget)',
                      'reference.append(to: &encoder)', 'encoder.append(segment.contentIdentity)',
                      'try Task.checkCancellation()']:
            with self.subTest(token=token):
                self.assertIn(token, source)
                self.assertTrue(gate.source_errors(source.replace(token, '/* ' + token + ' */'), summary))
        for token in ['volume.layout.components.indices.contains(component)',
                      'values: .calibrated', 'throw MedicalVolumeStatisticsRefusal.emptyPopulation',
                      'sampleCount: statistics.sampleCount',
                      'populationStandardDeviation: statistics.populationStandardDeviation']:
            with self.subTest(token=token):
                self.assertIn(token, summary)
                self.assertTrue(gate.source_errors(source, summary.replace(token, '/* ' + token + ' */')))

    def test_sampling_math_and_foreign_dependencies_are_rejected(self):
        source, summary = self.sources()
        for addition in ['import Metal', 'import DICOMAdapter', 'import OneRender',
                         'let copied = [UInt8]()', 'a.calibratedValue()', 'a.sampleVoxel()',
                         'value.squareRoot()', 'for z in 0..<3 {}']:
            self.assertTrue(gate.source_errors(source + '\n' + addition, summary))
            self.assertTrue(gate.source_errors(source, summary + '\n' + addition))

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
        for key in ['productAdopted', 'rendererAdded', 'samplerAdded', 'sourceParsingAdded',
                    'copiedLegacyCode', 'acceptanceClaim', 'releaseClaim']:
            self.assertTrue(gate.record_errors(dict(record, **{key: True})))
        self.assertTrue(gate.record_errors(dict(record, coreRevision='main')))


if __name__ == '__main__': unittest.main()
