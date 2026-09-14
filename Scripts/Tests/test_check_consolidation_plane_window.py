#!/usr/bin/env python3
# SPDX-License-Identifier: MIT
import json
import sys
import unittest
from pathlib import Path
sys.path.insert(0, str(Path(__file__).resolve().parents[1]))
import check_consolidation_plane_window as gate


class PlaneWindowBoundaryTests(unittest.TestCase):
    def test_required_delegation_and_binding(self):
        source = (gate.ROOT / gate.SOURCE).read_text()
        self.assertEqual(gate.source_errors(source), [])
        for token in gate.REQUIRED:
            with self.subTest(token=token):
                self.assertTrue(gate.source_errors(source.replace(token, 'removed')))

    def test_no_renderer_or_layer_leak(self):
        source = (gate.ROOT / gate.SOURCE).read_text()
        for token in ['import Metal', 'import OneRender', 'import SwiftUI', 'import VoxeliaMedical']:
            self.assertTrue(gate.source_errors(source + '\n' + token))

    def test_existing_algorithm_is_preserved(self):
        before = gate.command(gate.ROOT, 'git', 'show', gate.BASE + ':' + gate.EXISTING).stdout
        after = (gate.ROOT / gate.EXISTING).read_text()
        self.assertEqual(gate.existing_errors(before, after), [])
        for changed in [after + '\nimport Metal', after.replace('normalized', 'unbounded'),
                        after.replace('contentIdentity', 'wrongIdentity')]:
            self.assertTrue(gate.existing_errors(before, changed))

    def test_historical_sources_tests_dependencies_are_outside_scope(self):
        self.assertEqual(gate.inventory_errors(list(gate.ALLOWED)), [])
        for path in ['Package.swift', 'Package.resolved', 'Sources/Injected.swift',
                     'Tests/OldTests.swift', 'Scripts/' + gate.PREDECESSOR + '.py']:
            self.assertTrue(gate.inventory_errors([path]))

    def test_no_selection_input_expansion_or_qualification_claim(self):
        record = json.loads((gate.ROOT / gate.RECORD).read_text())
        self.assertEqual(gate.record_errors(record), [])
        for key in ['sourceCopiedFromLegacy', 'activeSelectionMade', 'inputProfileExpanded',
                    'acceptanceClaim', 'releaseClaim', 'liveProductAdoptionClaim']:
            self.assertTrue(gate.record_errors(dict(record, **{key: True})))
        self.assertTrue(gate.record_errors(dict(record, coreRevision='other')))


if __name__ == '__main__': unittest.main()
