#!/usr/bin/env python3
# SPDX-License-Identifier: MIT
"""Medical viewport semantics on the exact generic Core geometry successor."""
import json
import os
import re
import subprocess
import sys
import tempfile
from pathlib import Path

sys.dont_write_bytecode = True
os.environ['PYTHONDONTWRITEBYTECODE'] = '1'
from check_consolidation_scalar_stage_alignment import command

ROOT = Path(__file__).resolve().parents[1]
BASE = '34ee1bd29bfd06972436492abe8454d67a597403'
PREVIOUS_CORE = '1733b938f62b6bd8e676900f8677483b1d47ca44'
CORE = '8bd2c9b7dcaac5d8f73902d5219b15a4b66e650e'
SOURCE = 'Sources/VoxeliaMedical/MedicalPlaneViewport.swift'
RECORD = 'Governance/CONSOLIDATION_PLANE_VIEWPORT.json'
ALLOWED = {'AGENTS.md', 'Package.swift', 'Package.resolved', 'Scripts/conformance.sh', SOURCE, RECORD,
           'Tests/VoxeliaMedicalTests/MedicalPlaneViewportTests.swift',
           'Scripts/check_consolidation_viewport.py', 'Scripts/Tests/test_check_consolidation_viewport.py'}


def source_errors(source):
    errors = []
    code = re.sub(r'(?m)//[^\n]*', '', source)
    if set(re.findall(r'(?m)^\s*import\s+(\w+)', code)) != {'VoxeliaCore', 'VoxeliaImaging', 'VoxeliaSpatial'}:
        errors.append('viewport imports cross the Medical boundary')
    for token in ['let geometry = try ScalarPlaneViewport(referenceGrid: referencePrescription.grid,',
                  'prescription = MedicalPlanePrescription(grid: geometry.grid,',
                  'coordinateSpaceIdentity: referencePrescription.coordinateSpaceIdentity',
                  'convention: referencePrescription.convention',
                  'encoder.append(geometry.contentIdentity)',
                  'encoder.append(referencePrescription.coordinateSpaceIdentity.digest)',
                  'encoder.append(referencePrescription.convention.identifier.rawValue)',
                  'encoder.append(referencePrescription.convention.positiveX.rawValue)',
                  'encoder.append(referencePrescription.convention.positiveY.rawValue)',
                  'encoder.append(referencePrescription.convention.positiveZ.rawValue)']:
        if token not in code: errors.append('viewport applicability/delegation missing: ' + token)
    for token in ['DICOM', 'OneRender', 'CGImage', 'Metal', 'Task', 'ScalarGridSampling.execute',
                  'storedInteger(', 'min(', 'max(', 'sin(', 'cos(', 'scaled(by:']:
        if token in code: errors.append('interpretation/execution/geometry duplication in Medical: ' + token)
    return errors


def manifest_errors(before, after):
    return [] if before.count(PREVIOUS_CORE) == 1 and after == before.replace(PREVIOUS_CORE, CORE) else [
        'manifest differs beyond exact Core viewport revision']


def lock_errors(before, after):
    pins = json.loads(json.dumps(before['pins']))
    matches = [p for p in pins if p['identity'] == 'voxeliacore']
    if len(matches) != 1 or matches[0]['state'] != {'revision': PREVIOUS_CORE}:
        return ['predecessor Core lock differs']
    matches[0]['state'] = {'revision': CORE}
    if after.get('pins') != pins or after.get('version') != before['version'] or set(after) != set(before):
        return ['resolved graph differs beyond Core viewport revision']
    return []


def record_errors(record):
    if record.get('baseCommit') != BASE or record.get('coreRevision') != CORE or any(
            record.get(key) is not False for key in ['sourceCopiedFromLegacy', 'activeSelectionMade',
                                                    'acceptanceClaim', 'releaseClaim', 'liveProductAdoptionClaim']):
        return ['Medical viewport scope record differs']
    return []


def evaluate(root, replay=False):
    errors = []
    if command(root, 'git', 'merge-base', '--is-ancestor', BASE, 'HEAD').returncode:
        errors.append('Medical predecessor not retained')
    delta = command(root, 'git', 'diff', '--name-only', BASE, '--')
    untracked = command(root, 'git', 'ls-files', '--others', '--exclude-standard')
    if delta.returncode or untracked.returncode: return ['change inventory unavailable']
    if set(delta.stdout.splitlines() + untracked.stdout.splitlines()) - ALLOWED:
        errors.append('viewport scope exceeded or historical authority changed')
    if any(not (root / path).is_file() for path in ALLOWED): errors.append('required successor file missing')
    def before(path):
        result = command(root, 'git', 'show', BASE + ':' + path)
        if result.returncode: raise ValueError('missing predecessor: ' + path)
        return result.stdout
    errors.extend(manifest_errors(before('Package.swift'), (root / 'Package.swift').read_text()))
    errors.extend(lock_errors(json.loads(before('Package.resolved')), json.loads((root / 'Package.resolved').read_text())))
    if not (root / 'AGENTS.md').read_text().startswith(before('AGENTS.md')):
        errors.append('historical authority rewritten')
    errors.extend(source_errors((root / SOURCE).read_text()))
    errors.extend(record_errors(json.loads((root / RECORD).read_text())))
    if replay:
        with tempfile.TemporaryDirectory(prefix='medical-viewport-predecessor-', dir='/tmp') as directory:
            clone = Path(directory) / 'source'
            if command(root, 'git', 'clone', '--quiet', '--no-local', '--no-checkout', str(root), str(clone)).returncode:
                return errors + ['predecessor clone failed']
            if command(clone, 'git', 'checkout', '--quiet', '--detach', BASE).returncode:
                return errors + ['predecessor checkout failed']
            for args in [[sys.executable, 'Scripts/check_consolidation_plane_presentation.py', 'conformance'],
                         [sys.executable, '-m', 'unittest', 'discover', '-s', 'Scripts/Tests',
                          '-p', 'test_check_consolidation_plane_presentation.py']]:
                if command(clone, *args).returncode: errors.append('exact predecessor verification failed')
    return errors


def main():
    if sys.argv[1:] not in (['lint'], ['conformance']): return 2
    try: errors = evaluate(ROOT, replay=sys.argv[1] == 'conformance')
    except (OSError, ValueError, KeyError, subprocess.TimeoutExpired) as error:
        print(json.dumps({'status': 'failed', 'reason': str(error)})); return 2
    print(json.dumps({'gate': 'medical-plane-viewport', 'status': 'fail' if errors else 'pass',
                      'errors': errors, 'coreRevision': CORE}))
    return int(bool(errors))


if __name__ == '__main__': raise SystemExit(main())
