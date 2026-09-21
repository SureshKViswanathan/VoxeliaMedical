#!/usr/bin/env python3
# SPDX-License-Identifier: MIT
"""Additive exact fractional semantics; preserve all historical implementation."""
import hashlib
import json
import os
from pathlib import Path
import subprocess
import sys
import tempfile
sys.dont_write_bytecode = True
os.environ['PYTHONDONTWRITEBYTECODE'] = '1'
from check_consolidation_coordinates import command

ROOT = Path(__file__).resolve().parents[1]
BASE = 'aadfaf3608e87e48192722362dae0e9391ce7c1a'
BOUND = {'Sources/VoxeliaMedical/MedicalFractionalSegmentation.swift',
         'Sources/VoxeliaMedical/MedicalFractionalReferencePlanePlan.swift',
         'Tests/Probes/FractionalReferencePlane/Package.swift',
         'Tests/Probes/FractionalReferencePlane/Package.resolved',
         'Tests/Probes/FractionalReferencePlane/Sources/FractionalReferencePlaneProbe/main.swift',
         'Tests/VoxeliaMedicalTests/MedicalFractionalSegmentationTests.swift'}
RECORD = 'Governance/FRACTIONAL_SEGMENTATION.json'
LEDGER = 'Governance/REUSE_LEDGER.json'
ALLOWED = BOUND | {RECORD, LEDGER, 'AGENTS.md', 'Scripts/conformance.sh',
    'Tests/Probes/FractionalReferencePlane/README.md',
    'Scripts/check_fractional_segmentation.py', 'Scripts/Tests/test_check_fractional_segmentation.py'}


def inventory_errors(paths):
    return [] if set(paths) <= ALLOWED else ['change outside fractional inventory']


def record_errors(record):
    valid = record.get('baseCommit') == BASE and set(record.get('sourceSHA256', {})) == BOUND
    valid = valid and record.get('exactFractionalSemantics') is True
    valid = valid and all(record.get(key) is False for key in
                         ['inputProfileExpanded', 'acceptanceClaim', 'releaseClaim'])
    return [] if valid else ['fractional ownership or qualification claims differ']


def ledger_errors(prior, ledger):
    key = 'items' if 'items' in prior else 'entries'
    return [] if (ledger[key][:-1] == prior[key]
        and ledger[key][-1].get('id') == 'exact-fractional-segment'
        and dict(ledger, **{key: prior[key]}) == prior) else ['reuse history differs']


def source_errors(record, read):
    return ['reviewed source digest differs: ' + path for path in BOUND
        if hashlib.sha256(read(path)).hexdigest() != record.get('sourceSHA256', {}).get(path)]


def evaluate(root, replay=False):
    def git(*args):
        result = command(root, 'git', *args)
        if result.returncode: raise ValueError('Git reference unavailable')
        return result.stdout
    git('merge-base', '--is-ancestor', BASE, 'HEAD')
    errors = inventory_errors(git('diff', '--name-only', BASE, '--').splitlines()
        + git('ls-files', '--others', '--exclude-standard').splitlines())
    if any(not (root / path).is_file() or (root / path).is_symlink() for path in ALLOWED):
        return errors + ['required regular file missing']
    before = lambda path: git('show', BASE + ':' + path)
    if not (root / 'AGENTS.md').read_text().startswith(before('AGENTS.md')):
        errors.append('historical authority rewritten')
    errors += ledger_errors(json.loads(before(LEDGER)), json.loads((root / LEDGER).read_text()))
    expected = before('Scripts/conformance.sh').replace('check_segment_role', 'check_fractional_segmentation')
    if (root / 'Scripts/conformance.sh').read_text() != expected:
        errors.append('conformance routing differs')
    record = json.loads((root / RECORD).read_text())
    errors += record_errors(record)
    errors += source_errors(record, lambda path: (root / path).read_bytes())
    if replay:
        with tempfile.TemporaryDirectory(prefix='medical-fractional-predecessor-', dir='/tmp') as directory:
            clone = Path(directory) / 'source'
            if command(root, 'git', 'clone', '--quiet', '--shared', '--dissociate', '--no-checkout',
                       str(root), str(clone)).returncode:
                return errors + ['predecessor clone failed']
            if command(clone, 'git', 'checkout', '--quiet', '--detach', BASE).returncode:
                return errors + ['predecessor checkout failed']
            result = command(clone, 'sh', 'Scripts/conformance.sh')
            print(json.dumps({'reference': BASE, 'gate': 'conformance', 'exitCode': result.returncode}), flush=True)
            if result.returncode:
                print(result.stdout, flush=True)
                print(result.stderr, flush=True)
                errors.append('exact predecessor verification failed')
    return errors


if __name__ == '__main__':
    if sys.argv[1:] not in (['lint'], ['conformance']): raise SystemExit(2)
    try: errors = evaluate(ROOT, sys.argv[1] == 'conformance')
    except (OSError, ValueError, KeyError, IndexError, subprocess.SubprocessError) as error:
        print(json.dumps({'status': 'failed', 'reason': str(error)})); raise SystemExit(2)
    print(json.dumps({'gate': 'medical-fractional', 'status': 'fail' if errors else 'pass', 'errors': errors}))
    raise SystemExit(bool(errors))
