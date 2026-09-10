#!/usr/bin/env python3
# SPDX-License-Identifier: MIT
import json
import sys
import unittest
from pathlib import Path
sys.path.insert(0, str(Path(__file__).resolve().parents[1]))
import check_consolidation_full_depth as gate


class FullDepthBoundaryTests(unittest.TestCase):
    def test_current_source(self):
        self.assertEqual(gate.evaluate(gate.ROOT), [])

    def test_existing_source_and_graph_cannot_change(self):
        for path in ['Package.swift', 'Package.resolved', 'Sources/VoxeliaMedical/MedicalReformatPlan.swift']:
            self.assertTrue(gate.inventory_errors(gate.ALLOWED | {path}))

    def test_execution_and_source_substitution_cannot_enter(self):
        source = (gate.ROOT/gate.SOURCE).read_text()
        for candidate in [source + '\nimport Metal\n', source + '\nfunc execute() {}\n',
                          source.replace('source.field.fieldIdentity == sourceFieldIdentity', 'true')]:
            self.assertTrue(gate.source_errors(candidate))

    def test_qualification_and_owner_revision_are_explicit(self):
        record = json.loads((gate.ROOT/gate.RECORD).read_text())
        for key in ['productAdopted', 'samplerAdded', 'acceptanceClaim', 'releaseClaim']:
            self.assertTrue(gate.record_errors(dict(record, **{key: True})))
        self.assertTrue(gate.record_errors(dict(record, coreRevision='main')))


if __name__ == '__main__': unittest.main()
