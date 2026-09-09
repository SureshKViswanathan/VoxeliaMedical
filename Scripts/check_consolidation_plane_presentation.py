#!/usr/bin/env python3
# SPDX-License-Identifier: MIT
"""Bound Medical plane applicability and preserve its source/preset predecessor."""
import json
import os
import re
import subprocess
import sys
import tempfile
from pathlib import Path
sys.dont_write_bytecode = True
# Preserve the predecessor's clean-tree oracle in every nested Python process.
# make verify already supplies this; direct checker invocation must do so too.
os.environ["PYTHONDONTWRITEBYTECODE"] = "1"
from check_consolidation_scalar_stage_alignment import command

ROOT = Path(__file__).resolve().parents[1]
BASE = 'dbd9027d99d3ca383cef449f56c39915df7fe58e'
CORE = '1733b938f62b6bd8e676900f8677483b1d47ca44'
SOURCE = 'Sources/VoxeliaMedical/MedicalPlanePresentation.swift'
RECORD = 'Governance/CONSOLIDATION_PLANE_PRESENTATION.json'
ALLOWED = {'AGENTS.md', 'Scripts/conformance.sh', SOURCE, RECORD,
           'Tests/VoxeliaMedicalTests/MedicalPlanePresentationTests.swift',
           'Scripts/check_consolidation_plane_presentation.py',
           'Scripts/Tests/test_check_consolidation_plane_presentation.py'}


def source_errors(source):
    errors = []
    if set(re.findall(r'(?m)^\s*import\s+(\w+)', source)) != {'VoxeliaCore', 'VoxeliaImaging', 'VoxeliaRendering'}:
        errors.append('plane presentation owner imports differ')
    for token in ['pipeline.outputRange == .normalized',
                  'plan.request.field.fieldIdentity == sourceFieldIdentity',
                  'values.contentIdentity == valuePipelineIdentity',
                  'plan.outputValueDomain == inputValueDomain',
                  'if inputContract == .integralSourceSamples',
                  'plan.request.interpolation == .nearest, integralReduction',
                  'plan.request.depth.sampleCount == 1',
                  'plan.request.reduction == .maximum', 'plan.request.reduction == .minimum',
                  'throw MedicalPlanePresentationRefusal.integralReformatInputUnproven',
                  'mapping: .intensity(pipeline)', 'case uncalibratedGrayscale(RenderColorEncoding)']:
        if token not in source: errors.append('required applicability contract missing: ' + token)
    for token in ['DICOM', 'MTLBuffer', 'MetalRenderSession', 'ScalarGridSampling.execute', 'storedInteger(']:
        # DICOM may be mentioned in comments, but it must not enter executable
        # source; strip comment text before this supplemental boundary check.
        code = re.sub(r'//[^\n]*|/\*.*?\*/', '', source, flags=re.S)
        if token in code: errors.append('interpretation or execution embedded in Medical: ' + token)
    return errors


def evaluate(root, replay=False):
    errors = []
    if command(root, 'git', 'merge-base', '--is-ancestor', BASE, 'HEAD').returncode:
        errors.append('Medical predecessor not retained')
    delta = command(root, 'git', 'diff', '--name-only', BASE, '--')
    untracked = command(root, 'git', 'ls-files', '--others', '--exclude-standard')
    if delta.returncode or untracked.returncode: return ['change inventory unavailable']
    if set(delta.stdout.splitlines() + untracked.stdout.splitlines()) - ALLOWED:
        errors.append('plane presentation scope exceeded or historical source changed')
    if any(not (root/path).is_file() for path in ALLOWED): errors.append('required successor file missing')
    def before(path):
        result = command(root, 'git', 'show', BASE + ':' + path)
        if result.returncode: raise ValueError('missing predecessor: ' + path)
        return result.stdout
    for path in ['Package.swift', 'Package.resolved']:
        if (root/path).read_text() != before(path): errors.append('dependency graph changed: ' + path)
    if not (root/'AGENTS.md').read_text().startswith(before('AGENTS.md')):
        errors.append('historical authority rewritten')
    errors.extend(source_errors((root/SOURCE).read_text()))
    record = json.loads((root/RECORD).read_text())
    if record.get('baseCommit') != BASE or record.get('coreRevision') != CORE or any(
            record.get(key) is not False for key in ['sourceCopiedFromLegacy', 'activeSelectionMade',
                                                    'displayCalibrationClaim', 'acceptanceClaim', 'releaseClaim']):
        errors.append('plane presentation record binding differs')
    if replay:
        with tempfile.TemporaryDirectory(prefix='medical-plane-presentation-predecessor-') as directory:
            clone = Path(directory)/'source'
            if command(root, 'git', 'clone', '--quiet', '--no-local', '--no-checkout', str(root), str(clone)).returncode:
                return errors + ['predecessor clone failed']
            if command(clone, 'git', 'checkout', '--quiet', '--detach', BASE).returncode:
                return errors + ['predecessor checkout failed']
            for args in [[sys.executable, 'Scripts/check_consolidation_context_alignment.py', 'conformance'],
                         [sys.executable, '-m', 'unittest', 'discover', '-s', 'Scripts/Tests',
                          '-p', 'test_check_consolidation_context_alignment.py']]:
                if command(clone, *args).returncode: errors.append('exact predecessor verification failed')
    return errors


def main():
    if sys.argv[1:] not in (['lint'], ['conformance']): return 2
    try: errors = evaluate(ROOT, replay=sys.argv[1] == 'conformance')
    except (OSError, ValueError, KeyError, subprocess.TimeoutExpired) as error:
        print(json.dumps({'status': 'failed', 'reason': str(error)})); return 2
    print(json.dumps({'gate': 'medical-plane-presentation', 'status': 'fail' if errors else 'pass',
                      'errors': errors, 'coreRevision': CORE}))
    return int(bool(errors))


if __name__ == '__main__': raise SystemExit(main())
