#!/usr/bin/env python3
# SPDX-License-Identifier: MIT
"""Bounded fractional VOI successor; no clinical or product adoption claim."""
import hashlib
import json
from pathlib import Path
import sys
import tempfile
sys.dont_write_bytecode = True
from check_fractional_segmentation import command

ROOT = Path(__file__).resolve().parents[1]
BASE = 'f96ad68b57c4327f183da55f6738c058c684bba9'
NAME = 'check_fractional_voi_input'
RECORD = 'Governance/FRACTIONAL_VOI_INPUT.json'
BOUND = set(["Sources/VoxeliaMedical/MedicalPlanePresentation.swift","Tests/VoxeliaMedicalTests/MedicalPlanePresentationTests.swift"])
ALLOWED = BOUND | {RECORD, 'AGENTS.md', 'Scripts/conformance.sh',
    'Scripts/' + NAME + '.py', 'Scripts/Tests/test_' + NAME + '.py', 'Governance/REUSE_LEDGER.json'}


def inventory_errors(paths):
    return [] if set(paths) <= ALLOWED else ['change outside fractional VOI inventory']


def record_errors(record):
    hashes = record.get('sourceSHA256')
    valid = record.get('baseCommit') == BASE and isinstance(hashes, dict) and set(hashes) == BOUND
    valid = valid and all(record.get(k) is True for k in [
        'explicitOptInOnly', 'preservesSourceValues', 'coreOwnsNumerics',
        'unreconstructedSourceSamplesOnly', 'preservesPredecessors'])
    valid = valid and all(record.get(k) is False for k in [
        'clinicalClaim', 'releaseClaim', 'productAdopted', 'allPlatformsQualified'])
    return [] if valid else ['fractional VOI contract claims differ']


def source_errors(root, record):
    return ['reviewed digest differs: ' + path for path in BOUND
            if hashlib.sha256((root / path).read_bytes()).hexdigest()
            != record.get('sourceSHA256', {}).get(path)]


def evaluate(root, replay=False):
    def git(*args):
        result = command(root, 'git', *args)
        if result.returncode:
            raise ValueError('Git input unavailable')
        return result.stdout
    git('merge-base', '--is-ancestor', BASE, 'HEAD')
    errors = inventory_errors(git('diff', '--name-only', BASE, '--').splitlines()
        + git('ls-files', '--others', '--exclude-standard').splitlines())
    if any(not (root / p).is_file() or (root / p).is_symlink() for p in ALLOWED):
        return errors + ['required regular file missing']
    before = lambda p: git('show', BASE + ':' + p)
    if not (root / 'AGENTS.md').read_text().startswith(before('AGENTS.md')):
        errors.append('historical authority rewritten')
    for path in ['Package.swift', 'Package.resolved']:
        if (root / path).read_text() != before(path):
            errors.append('dependency graph changed: ' + path)
    expected = before('Scripts/conformance.sh').replace('check_plane_region_projection', NAME)
    if (root / 'Scripts/conformance.sh').read_text() != expected:
        errors.append('conformance routing differs')
    prior = json.loads(before('Governance/REUSE_LEDGER.json'))
    ledger = json.loads((root / 'Governance/REUSE_LEDGER.json').read_text())
    key = 'items' if 'items' in prior else 'entries'
    if ledger[key][:-1] != prior[key] or ledger[key][-1].get('id') != 'fractional-voi-source-samples':
        errors.append('reuse history differs')
    if dict(ledger, **{key: prior[key]}) != prior:
        errors.append('reuse metadata differs')
    record = json.loads((root / RECORD).read_text())
    errors += record_errors(record)
    errors += source_errors(root, record)
    if replay:
        with tempfile.TemporaryDirectory(prefix='fractional-voi-predecessor-', dir='/tmp') as directory:
            clone = Path(directory) / 'source'
            if command(root, 'git', 'clone', '--quiet', '--shared', '--dissociate', '--no-checkout',
                       str(root), str(clone)).returncode:
                return errors + ['reference clone failed']
            if command(clone, 'git', 'checkout', '--quiet', '--detach', BASE).returncode:
                return errors + ['reference checkout failed']
            result = command(clone, 'bash', 'Scripts/conformance.sh')
            print(json.dumps({'reference': BASE, 'gate': 'conformance', 'exitCode': result.returncode}), flush=True)
            if result.returncode:
                print(result.stdout, result.stderr)
                errors.append('exact predecessor failed')
    return errors


if __name__ == '__main__':
    if sys.argv[1:] not in (['lint'], ['conformance']):
        raise SystemExit(2)
    try:
        errors = evaluate(ROOT, replay=sys.argv[1] == 'conformance')
    except (OSError, ValueError, KeyError, IndexError) as error:
        errors = [str(error)]
    print(json.dumps({'gate': 'fractional-voi-input', 'errors': errors}))
    raise SystemExit(bool(errors))
