#!/usr/bin/env python3
# SPDX-License-Identifier: MIT
"""Additive total-distance uncertainty with exact predecessor preservation."""
import hashlib
import json
from pathlib import Path
import sys
import tempfile
sys.dont_write_bytecode = True
from check_fractional_segmentation import command

ROOT = Path(__file__).resolve().parents[1]
BASE = '5a198c3822eb42d2a7cfa526caeae26b23a73c75'
CORE = '4f37b72ff5c6aec697003653e44cf2e026ccc475'
SOURCE = 'Sources/VoxeliaMedical/MedicalImageFrameDistanceUncertainty.swift'
TEST = 'Tests/VoxeliaMedicalTests/MedicalImageFrameDistanceUncertaintyTests.swift'
REPAIRS = {'Tests/VoxeliaMedicalTests/MedicalFractionalBrushTests.swift',
           'Tests/VoxeliaMedicalTests/MedicalFractionalEditingTests.swift'}
BOUND = {SOURCE, TEST} | REPAIRS
RECORD = 'Governance/IMAGE_FRAME_DISTANCE_UNCERTAINTY.json'
LEDGER = 'Governance/REUSE_LEDGER.json'
ALLOWED = BOUND | {RECORD, LEDGER, 'AGENTS.md', 'Scripts/conformance.sh',
    'Scripts/check_image_frame_distance_uncertainty.py',
    'Scripts/Tests/test_check_image_frame_distance_uncertainty.py'}
REQUIRED = ['standardUncertaintyMM: Double', 'try Task.checkCancellation()',
    'distance(from: start, to: end, coordinateStandardUncertaintyMM: 0)',
    'MedicalMeasurement(value: evaluated.measurement.value,',
    'standardUncertainty: standardUncertaintyMM, unit: evaluated.measurement.unit)',
    'calibration: evaluated.calibration', 'sourceFrameIdentity: evaluated.sourceFrameIdentity']


def inventory_errors(paths):
    return [] if set(paths) <= ALLOWED else ['change outside total-distance inventory']


def contract_errors(source):
    errors = ['missing distance invariant: ' + token for token in REQUIRED if token not in source]
    for token in ['import Metal', 'import DICOM', 'polylineLength(', '.squareRoot(', 'sqrt(', 'fatalError(', 'try!']:
        if token in source:
            errors.append('distance ownership or safety boundary differs: ' + token)
    return errors


def repair_errors(before, after):
    old = 'withUnsafeCurrentTask { $0?.cancel() }'
    replacement = 'unsafe withUnsafeCurrentTask { unsafe $0?.cancel() }'
    return [] if old in before and after == before.replace(old, replacement) else ['test repair exceeds annotations']


def record_errors(record):
    hashes = record.get('sourceSHA256')
    valid = record.get('baseCommit') == BASE and isinstance(hashes, dict) and set(hashes) == BOUND
    valid = valid and record.get('verifiedCoreCommit') == CORE
    valid = valid and all(record.get(k) is True for k in
        ['preservesExistingDistance', 'retainsExplicitTotalUncertainty', 'strictMemorySafetyAnnotationOnly'])
    valid = valid and all(record.get(k) is False for k in ['acceptanceClaim', 'releaseClaim', 'productAdopted'])
    return [] if valid else ['total-distance claims differ']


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
    for path in REPAIRS:
        errors += repair_errors(before(path), (root / path).read_text())
    prior = json.loads(before(LEDGER))
    ledger = json.loads((root / LEDGER).read_text())
    key = 'items' if 'items' in prior else 'entries'
    if ledger[key][:-1] != prior[key] or ledger[key][-1].get('id') != 'image-frame-total-distance-uncertainty':
        errors.append('reuse history differs')
    if dict(ledger, **{key: prior[key]}) != prior:
        errors.append('reuse metadata differs')
    expected = before('Scripts/conformance.sh').replace('check_image_frame_editing',
                                                      'check_image_frame_distance_uncertainty')
    if (root / 'Scripts/conformance.sh').read_text() != expected:
        errors.append('conformance routing differs')
    record = json.loads((root / RECORD).read_text())
    errors += record_errors(record)
    for path in BOUND:
        if hashlib.sha256((root / path).read_bytes()).hexdigest() != record['sourceSHA256'].get(path):
            errors.append('reviewed digest differs: ' + path)
    errors += contract_errors((root / SOURCE).read_text())
    if replay:
        with tempfile.TemporaryDirectory(prefix='medical-distance-predecessor-', dir='/tmp') as directory:
            clone = Path(directory) / 'source'
            if command(root, 'git', 'clone', '--quiet', '--shared', '--dissociate', '--no-checkout',
                       str(root), str(clone)).returncode:
                return errors + ['reference clone failed']
            if command(clone, 'git', 'checkout', '--quiet', '--detach', BASE).returncode:
                return errors + ['reference checkout failed']
            result = command(clone, 'sh', 'Scripts/conformance.sh')
            print(json.dumps({'reference': BASE, 'gate': 'conformance', 'exitCode': result.returncode}), flush=True)
            if result.returncode:
                errors.append('exact predecessor failed')
    return errors


if __name__ == '__main__':
    if sys.argv[1:] not in (['lint'], ['conformance']):
        raise SystemExit(2)
    try:
        errors = evaluate(ROOT, replay=sys.argv[1] == 'conformance')
    except (OSError, ValueError, KeyError) as error:
        print(json.dumps({'status': 'failed', 'reason': str(error)}))
        raise SystemExit(2)
    print(json.dumps({'gate': 'medical-total-distance-uncertainty', 'errors': errors}))
    raise SystemExit(bool(errors))
