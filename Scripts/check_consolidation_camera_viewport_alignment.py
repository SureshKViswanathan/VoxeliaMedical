#!/usr/bin/env python3
# SPDX-License-Identifier: MIT
"""Exact Core camera viewport repin; Medical translation and input profiles remain unchanged."""
import json
import os
import subprocess
import sys
import tempfile
from pathlib import Path

sys.dont_write_bytecode = True
os.environ['PYTHONDONTWRITEBYTECODE'] = '1'
from check_consolidation_coordinates import command

ROOT = Path(__file__).resolve().parents[1]
BASE = 'f7d81ba8c88aff9c084046ef703fdf2d9e9aff49'
PREVIOUS_CORE = '440df3538e6a369411a04087c5823507d3d780e2'
CORE = '68a355e4f8aff10af2002a6683def703d833a8ed'
RECORD = 'Governance/CONSOLIDATION_CAMERA_VIEWPORT_ALIGNMENT.json'
ALLOWED = {'AGENTS.md', 'Package.swift', 'Package.resolved', 'Scripts/conformance.sh', RECORD,
           'Scripts/check_consolidation_camera_viewport_alignment.py',
           'Scripts/Tests/test_check_consolidation_camera_viewport_alignment.py'}


def manifest_errors(before, after):
    return [] if before.count(PREVIOUS_CORE) == 1 and after == before.replace(PREVIOUS_CORE, CORE) else [
        'manifest differs beyond the exact Core camera viewport revision']


def lock_errors(before, after):
    pins = json.loads(json.dumps(before['pins']))
    matches = [p for p in pins if p['identity'] == 'voxeliacore']
    if len(matches) != 1 or matches[0]['state'] != {'revision': PREVIOUS_CORE}:
        return ['predecessor Core lock differs']
    matches[0]['state'] = {'revision': CORE}
    return [] if after.get('pins') == pins and after.get('version') == before['version'] and set(after) == set(before) else [
        'resolved graph differs beyond the Core camera viewport revision']


def inventory_errors(changed):
    return [] if not set(changed) - ALLOWED else ['Medical dependency-only scope exceeded']


def record_errors(record):
    if record.get('baseCommit') != BASE or record.get('coreRevision') != CORE or any(record.get(key) is not False
            for key in ['medicalBehaviorChanged', 'inputProfileExpanded', 'acceptanceClaim', 'releaseClaim']):
        return ['Medical camera-viewport alignment scope differs']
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
    if replay:
        with tempfile.TemporaryDirectory(prefix='medical-camera-viewport-predecessor-', dir='/tmp') as directory:
            clone = Path(directory) / 'source'
            if command(root, 'git', 'clone', '--quiet', '--no-local', '--no-checkout', str(root), str(clone)).returncode:
                return errors + ['predecessor clone failed']
            if command(clone, 'git', 'checkout', '--quiet', '--detach', BASE).returncode:
                return errors + ['predecessor checkout failed']
            for args in [[sys.executable, 'Scripts/check_consolidation_camera_raster_alignment.py', 'conformance'],
                         [sys.executable, '-m', 'unittest', 'discover', '-s', 'Scripts/Tests',
                          '-p', 'test_check_consolidation_camera_raster_alignment.py']]:
                if command(clone, *args).returncode: errors.append('exact predecessor verification failed')
    return errors


if __name__ == '__main__':
    if sys.argv[1:] not in (['lint'], ['conformance']): raise SystemExit(2)
    try: errors = evaluate(ROOT, sys.argv[1] == 'conformance')
    except (OSError, ValueError, KeyError, subprocess.TimeoutExpired) as error:
        print(json.dumps({'status': 'failed', 'reason': str(error)})); raise SystemExit(2)
    print(json.dumps({'gate': 'medical-camera viewport-alignment', 'status': 'fail' if errors else 'pass', 'errors': errors}))
    raise SystemExit(bool(errors))
