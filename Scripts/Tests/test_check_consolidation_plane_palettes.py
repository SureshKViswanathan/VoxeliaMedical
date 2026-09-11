#!/usr/bin/env python3
# SPDX-License-Identifier: MIT
import json
from pathlib import Path
import sys
import unittest
sys.path.insert(0, str(Path(__file__).resolve().parents[1]))
import check_consolidation_plane_palettes as gate

class PlanePaletteBoundaryTests(unittest.TestCase):
    def sources(self):
        return {Path(p).name: (gate.ROOT / p).read_text() for p in gate.BOUND if p.startswith('Sources/')}

    def test_live(self):
        self.assertEqual(gate.evaluate(gate.ROOT), [])

    def test_source_and_response_authority(self):
        original=self.sources()
        mutations={
          'MedicalPlaneColorPalette.swift':['pipeline.outputRange == .normalized', 'pipeline.outputMapping == nil',
            'postLookup: pipeline.postLookup', 'outputMapping: .transferFunction', '.iecSRGB', 'hot-iron.v1', 'spectrum.v1', 'cool-warm.v1', 'bone.v1'],
          'MedicalPlanePresentation.swift':['frameIdentity == sourceFrameIdentity', 'values.contentIdentity == valuePipelineIdentity',
            'outputValueDomain == inputValueDomain', 'request.interpolation == .nearest',
            'mapping = .intensity(pipeline)', 'encoding = palette.colorEncoding', 'mapping = .rgb(try palette.mapping(after: pipeline))'],
          'MedicalPlanePresentationAdjustment.swift':['var final = original.outputMapping', 'final = try Self.inverted(output)', 'outputMapping: final']}
        for name,tokens in mutations.items():
            for token in tokens:
                with self.subTest(token=token):
                    self.assertIn(token,original[name]);changed=dict(original)
                    changed[name]=changed[name].replace(token,'/* '+token+' */')
                    self.assertTrue(gate.source_errors(changed))

    def test_exact_graph_and_inventory(self):
        before=gate.command(gate.ROOT,'git','show',gate.BASE+':Package.swift').stdout
        self.assertEqual(gate.manifest_errors(before,(gate.ROOT/'Package.swift').read_text()),[])
        self.assertTrue(gate.manifest_errors(before,(gate.ROOT/'Package.swift').read_text().replace(gate.CORE,'main')))
        prior=json.loads(gate.command(gate.ROOT,'git','show',gate.BASE+':Package.resolved').stdout)
        lock=json.loads((gate.ROOT/'Package.resolved').read_text())
        self.assertEqual(gate.lock_errors(prior,lock),[])
        lock['pins'].append(dict(lock['pins'][0],identity='foreign'))
        self.assertTrue(gate.lock_errors(prior,lock))
        self.assertTrue(gate.inventory_errors(gate.ALLOWED|{'Sources/VoxeliaMedical/MedicalPresets.swift'}))

    def test_no_new_renderer_or_quantization(self):
        for name in self.sources():
            for token in ['import Metal','import DICOMAdapter','import OneRender','a.sampleVoxel()', 'UInt8(value)', 'value.rounded()', 'try! work()']:
                changed=self.sources();changed[name]+='\n'+token
                self.assertTrue(gate.source_errors(changed))

    def test_claims_remain_bounded(self):
        r=json.loads((gate.ROOT/gate.RECORD).read_text())
        for key,value in r.items():
            if isinstance(value,bool):self.assertTrue(gate.record_errors(dict(r,**{key:not value})))
        self.assertTrue(gate.record_errors(dict(r,coreRevision='main')))

if __name__=='__main__':unittest.main()
