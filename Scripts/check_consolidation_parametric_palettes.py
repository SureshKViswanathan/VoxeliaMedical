#!/usr/bin/env python3
# SPDX-License-Identifier: MIT
"""Bounded Medical parametric display catalog with immutable predecessor replay."""
import hashlib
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
BASE = '40809182fe1d85669c7552383b8c6ded5d847965'
CORE = 'be5f017fa788633012215eef0946969622b0f350'
RECORD = 'Governance/CONSOLIDATION_PARAMETRIC_PALETTES.json'
BOUND = {'Sources/VoxeliaMedical/MedicalParametricPalette.swift', 'Tests/VoxeliaMedicalTests/MedicalParametricPaletteTests.swift'}
ALLOWED = BOUND | {'AGENTS.md', 'Governance/REUSE_LEDGER.json', RECORD, 'Scripts/conformance.sh',
    'Scripts/check_consolidation_parametric_palettes.py', 'Scripts/Tests/test_check_consolidation_parametric_palettes.py'}

def inventory_errors(changed):
    return [] if not set(changed) - ALLOWED else ['parametric palette scope exceeded']

def record_errors(record):
    valid = record.get('baseCommit') == BASE and record.get('coreRevision') == CORE
    valid = valid and set(record.get('sourceSHA256', {})) == BOUND and record.get('medicalBehaviorChanged') is True
    valid = valid and all(record.get(k) is False for k in ['copiedLegacyCode', 'inputProfileExpanded', 'acceptanceClaim', 'releaseClaim'])
    return [] if valid else ['parametric palette scope or claims differ']

def evaluate(root, replay=False):
    errors = []
    delta = command(root, 'git', 'diff', '--name-only', BASE, '--')
    untracked = command(root, 'git', 'ls-files', '--others', '--exclude-standard')
    if delta.returncode or untracked.returncode: return ['change inventory unavailable']
    errors.extend(inventory_errors(delta.stdout.splitlines() + untracked.stdout.splitlines()))
    if any(not (root / path).is_file() for path in ALLOWED): errors.append('required successor file missing')
    if command(root, 'git', 'merge-base', '--is-ancestor', BASE, 'HEAD').returncode:
        errors.append('Medical predecessor not retained')
    def before(path):
        result = command(root, 'git', 'show', BASE + ':' + path)
        if result.returncode: raise ValueError('missing predecessor: ' + path)
        return result.stdout
    for path in ['Package.swift', 'Package.resolved']:
        if (root / path).read_text() != before(path): errors.append('package graph changed')
    if not (root / 'AGENTS.md').read_text().startswith(before('AGENTS.md')):
        errors.append('historical authority rewritten')
    prior = json.loads(before('Governance/REUSE_LEDGER.json'))['entries']
    if json.loads((root / 'Governance/REUSE_LEDGER.json').read_text())['entries'][:len(prior)] != prior:
        errors.append('historical reuse rewritten')
    record = json.loads((root / RECORD).read_text())
    errors.extend(record_errors(record))
    for path, digest in record.get('sourceSHA256', {}).items():
        if path not in BOUND or hashlib.sha256((root / path).read_bytes()).hexdigest() != digest:
            errors.append('source binding differs: ' + path)
    expected = before('Scripts/conformance.sh').replace('check_consolidation_support_span_alignment', 'check_consolidation_parametric_palettes')
    if (root / 'Scripts/conformance.sh').read_text() != expected: errors.append('conformance routing differs')
    if replay:
        with tempfile.TemporaryDirectory(prefix='medical-parametric-palette-predecessor-', dir='/tmp') as directory:
            clone = Path(directory) / 'source'
            if command(root, 'git', 'clone', '--quiet', '--no-local', '--no-checkout', str(root), str(clone)).returncode:
                return errors + ['predecessor clone failed']
            if command(clone, 'git', 'checkout', '--quiet', '--detach', BASE).returncode:
                return errors + ['predecessor checkout failed']
            for args in [[sys.executable, 'Scripts/check_consolidation_support_span_alignment.py', 'conformance'],
                         [sys.executable, '-m', 'unittest', 'discover', '-s', 'Scripts/Tests',
                          '-p', 'test_check_consolidation_support_span_alignment.py']]:
                if command(clone, *args).returncode: errors.append('exact predecessor verification failed')
    return errors


if __name__ == '__main__':
    if sys.argv[1:] not in (['lint'], ['conformance']): raise SystemExit(2)
    try: errors = evaluate(ROOT, sys.argv[1] == 'conformance')
    except (OSError, ValueError, KeyError, subprocess.TimeoutExpired) as error:
        print(json.dumps({'status': 'failed', 'reason': str(error)})); raise SystemExit(2)
    print(json.dumps({'gate': 'medical-parametric-palette-alignment', 'status': 'fail' if errors else 'pass', 'errors': errors}))
    raise SystemExit(bool(errors))
