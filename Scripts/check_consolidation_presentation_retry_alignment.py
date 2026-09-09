#!/usr/bin/env python3
# SPDX-License-Identifier: MIT
"""Exact shared-context presentation retry Core alignment; Medical behavior remains unchanged."""
from __future__ import annotations
import json
import subprocess
import sys
import tempfile
from pathlib import Path
sys.dont_write_bytecode = True
from check_consolidation_scalar_stage_alignment import command

ROOT = Path(__file__).resolve().parents[1]
BASE = '4e8d509302cd99c5143556d7cca35195f4f2723b'
PREVIOUS_CORE = '63969e0216499ea00954dba17940ae6c3c70201d'
CORE = '7fe568f4af7204418189854ffb33c0622768ddaf'
RECORD = 'Governance/CONSOLIDATION_PRESENTATION_RETRY_ALIGNMENT.json'
ALLOWED = {'AGENTS.md', 'Package.swift', 'Package.resolved', 'Scripts/conformance.sh',
           'Scripts/check_consolidation_presentation_retry_alignment.py',
           'Scripts/Tests/test_check_consolidation_presentation_retry_alignment.py', RECORD}


def manifest_errors(before: str, after: str) -> list[str]:
    return [] if before.count(PREVIOUS_CORE) == 1 and after == before.replace(PREVIOUS_CORE, CORE) else [
        'manifest differs beyond the verified Core revision']


def lock_errors(before: dict, after: dict) -> list[str]:
    pins = json.loads(json.dumps(before['pins']))
    matches = [pin for pin in pins if pin['identity'] == 'voxeliacore']
    if len(matches) != 1 or matches[0]['state'] != {'revision': PREVIOUS_CORE}:
        return ['predecessor Core lock differs']
    matches[0]['state'] = {'revision': CORE}
    return [] if after.get('pins') == pins and after.get('version') == before['version'] else [
        'resolved graph differs beyond Core alignment']


def evaluate(root: Path, replay: bool = False) -> list[str]:
    errors = []
    if command(root, 'git', 'merge-base', '--is-ancestor', BASE, 'HEAD').returncode:
        errors.append('Medical predecessor not retained')
    delta = command(root, 'git', 'diff', '--name-only', BASE, '--')
    untracked = command(root, 'git', 'ls-files', '--others', '--exclude-standard')
    if delta.returncode or untracked.returncode: return ['change inventory unavailable']
    if set(delta.stdout.splitlines() + untracked.stdout.splitlines()) - ALLOWED:
        errors.append('dependency-only Medical scope exceeded')
    def before(path):
        result = command(root, 'git', 'show', BASE + ':' + path)
        if result.returncode: raise ValueError('missing predecessor: ' + path)
        return result.stdout
    errors.extend(manifest_errors(before('Package.swift'), (root/'Package.swift').read_text()))
    errors.extend(lock_errors(json.loads(before('Package.resolved')), json.loads((root/'Package.resolved').read_text())))
    record = json.loads((root/RECORD).read_text())
    if record.get('baseCommit') != BASE or record.get('coreRevision') != CORE or any(
        record.get(key) is not False for key in ['medicalBehaviorChanged', 'acceptanceClaim', 'releaseClaim']):
        errors.append('alignment scope record differs')
    if replay:
        with tempfile.TemporaryDirectory(prefix='voxelia-medical-presentation retry-alignment-') as directory:
            clone = Path(directory)/'source'
            if command(root, 'git', 'clone', '--quiet', '--no-local', '--no-checkout', str(root), str(clone)).returncode:
                return errors + ['predecessor clone failed']
            if command(clone, 'git', 'checkout', '--quiet', '--detach', BASE).returncode:
                return errors + ['predecessor checkout failed']
            for args in [[sys.executable, 'Scripts/check_consolidation_readback_alignment.py', 'conformance'],
                         [sys.executable, '-m', 'unittest', 'discover', '-s', 'Scripts/Tests',
                          '-p', 'test_check_consolidation_readback_alignment.py']]:
                if command(clone, *args).returncode: errors.append('exact predecessor verification failed')
    return errors


def main() -> int:
    if sys.argv[1:] not in (['lint'], ['conformance']): return 2
    try: errors = evaluate(ROOT, replay=sys.argv[1] == 'conformance')
    except (OSError, ValueError, KeyError, subprocess.TimeoutExpired) as error:
        print(json.dumps({'status': 'failed', 'reason': str(error)})); return 2
    print(json.dumps({'gate': 'medical-presentation retry-alignment', 'status': 'fail' if errors else 'pass',
                      'errors': errors, 'coreRevision': CORE}))
    return int(bool(errors))

if __name__ == '__main__': raise SystemExit(main())
