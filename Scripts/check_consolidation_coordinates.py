#!/usr/bin/env python3
# SPDX-License-Identifier: MIT
"""Source-bound image geometry and exact Core coordinate adoption."""
import json
import os
import subprocess
import sys
import tempfile
from pathlib import Path

sys.dont_write_bytecode = True
os.environ['PYTHONDONTWRITEBYTECODE'] = '1'
from check_consolidation_plane_window import command

ROOT = Path(__file__).resolve().parents[1]
BASE = '4e594395ff20e0d84f7b9c16e31e94f025ef6b8d'
PREVIOUS_CORE = '0556ca1f1b4f0f66407c36aea8d7136016b72e3f'
CORE = '82b4b56a0f928f60c7cbb082e2714d626ae7bb8e'
RECORD = 'Governance/CONSOLIDATION_IMAGE_GEOMETRY.json'
ALLOWED = {'AGENTS.md', 'Package.swift', 'Package.resolved', 'Scripts/conformance.sh', RECORD,
           'Scripts/check_consolidation_coordinates.py',
           'Scripts/Tests/test_check_consolidation_coordinates.py',
           'Sources/VoxeliaMedical/MedicalImageGeometry.swift', 'Tests/VoxeliaMedicalTests/MedicalImageGeometryTests.swift'}


def source_errors(source):
    import re
    code = re.sub(r'(?m)//[^\n]*', '', source)
    errors = []
    if set(re.findall(r'(?m)^\s*import\s+(\w+)', code)) != {'VoxeliaCore', 'VoxeliaImaging', 'VoxeliaSpatial'}:
        errors.append('Medical geometry dependency boundary differs')
    for token in ['DICOM', 'Metal', 'CGImage', 'Task', 'storedInteger(', 'ScalarGridSampling.execute', 'try!']:
        if token in code: errors.append('interpretation or execution added to Medical')
    for token in ['source.field.requireSourceVolume().geometry', 'slab.thicknessMM == 0',
                  'location.sourceFieldIdentity == sourceFieldIdentity', 'try volume.contains',
                  'MedicalMeasurementAlgorithms.distance(', 'stack.sourceFieldIdentity == sourceFieldIdentity']:
        if token not in code: errors.append('source applicability missing: ' + token)
    return errors


def manifest_errors(before, after):
    return [] if before.count(PREVIOUS_CORE) == 1 and after == before.replace(PREVIOUS_CORE, CORE) else [
        'manifest differs beyond the exact Core coordinate revision']


def lock_errors(before, after):
    pins = json.loads(json.dumps(before['pins']))
    matches = [p for p in pins if p['identity'] == 'voxeliacore']
    if len(matches) != 1 or matches[0]['state'] != {'revision': PREVIOUS_CORE}:
        return ['predecessor Core lock differs']
    matches[0]['state'] = {'revision': CORE}
    return [] if after.get('pins') == pins and after.get('version') == before['version'] and set(after) == set(before) else [
        'resolved graph differs beyond the Core coordinate revision']


def inventory_errors(changed):
    return [] if not set(changed) - ALLOWED else ['Medical dependency-only scope exceeded']


def record_errors(record):
    if record.get('baseCommit') != BASE or record.get('coreRevision') != CORE or any(record.get(key) is not False
            for key in ['sourceCopiedFromLegacy', 'inputProfileExpanded', 'acceptanceClaim', 'releaseClaim']):
        return ['Medical coordinate alignment scope differs']
    return []


def evaluate(root, replay=False):
    errors = []
    delta = command(root, 'git', 'diff', '--name-only', BASE, '--')
    untracked = command(root, 'git', 'ls-files', '--others', '--exclude-standard')
    if delta.returncode or untracked.returncode: return ['change inventory unavailable']
    errors.extend(inventory_errors(delta.stdout.splitlines() + untracked.stdout.splitlines()))
    if any(not (root / path).is_file() for path in ALLOWED): errors.append('required alignment file missing')
    if command(root, 'git', 'merge-base', '--is-ancestor', BASE, 'HEAD').returncode:
        errors.append('Medical predecessor not retained')
    def before(path):
        result = command(root, 'git', 'show', BASE + ':' + path)
        if result.returncode: raise ValueError('missing predecessor: ' + path)
        return result.stdout
    errors.extend(manifest_errors(before('Package.swift'), (root / 'Package.swift').read_text()))
    errors.extend(lock_errors(json.loads(before('Package.resolved')), json.loads((root / 'Package.resolved').read_text())))
    if not (root / 'AGENTS.md').read_text().startswith(before('AGENTS.md')):
        errors.append('historical authority rewritten')
    errors.extend(record_errors(json.loads((root / RECORD).read_text())))
    expected = before('Scripts/conformance.sh').replace('check_consolidation_plane_window.py',
                                                      'check_consolidation_coordinates.py')
    if (root / 'Scripts/conformance.sh').read_text() != expected:
        errors.append('verification entrypoint differs beyond successor routing')
    errors.extend(source_errors((root / 'Sources/VoxeliaMedical/MedicalImageGeometry.swift').read_text()))
    if replay:
        with tempfile.TemporaryDirectory(prefix='adapter-reference-predecessor-', dir='/tmp') as directory:
            clone = Path(directory) / 'source'
            if command(root, 'git', 'clone', '--quiet', '--no-local', '--no-checkout', str(root), str(clone)).returncode:
                return errors + ['predecessor clone failed']
            if command(clone, 'git', 'checkout', '--quiet', '--detach', BASE).returncode:
                return errors + ['predecessor checkout failed']
            for args in [[sys.executable, 'Scripts/check_consolidation_plane_window.py', 'conformance'],
                         [sys.executable, '-m', 'unittest', 'discover', '-s', 'Scripts/Tests',
                          '-p', 'test_check_consolidation_plane_window.py']]:
                if command(clone, *args).returncode: errors.append('exact predecessor verification failed')
    return errors


if __name__ == '__main__':
    if sys.argv[1:] not in (['lint'], ['conformance']): raise SystemExit(2)
    try: errors = evaluate(ROOT, sys.argv[1] == 'conformance')
    except (OSError, ValueError, KeyError, subprocess.TimeoutExpired) as error:
        print(json.dumps({'status': 'failed', 'reason': str(error)})); raise SystemExit(2)
    print(json.dumps({'gate': 'coordinate-alignment', 'status': 'fail' if errors else 'pass', 'errors': errors}))
    raise SystemExit(bool(errors))
