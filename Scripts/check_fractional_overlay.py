#!/usr/bin/env python3
# SPDX-License-Identifier: MIT
"""Source-bound fractional display delegation; no qualification claim."""
import hashlib
import json
from pathlib import Path
import sys
import tempfile
sys.dont_write_bytecode = True
from check_fractional_segmentation import command

ROOT = Path(__file__).resolve().parents[1]
BASE = '2b6f4fde57601d6335632f92182f1cf7b130615f'
SOURCE = 'Sources/VoxeliaMedical/MedicalFractionalSegmentationDisplayPlan.swift'
TEST = 'Tests/VoxeliaMedicalTests/MedicalFractionalOverlayTests.swift'
RECORD = 'Governance/FRACTIONAL_OVERLAY.json'
LEDGER = 'Governance/REUSE_LEDGER.json'
BOUND = {SOURCE, TEST}
OLD_CORE = '684875bd08ee6b43293428e710f3016eeb551a73'
CORE = 'bc1a546ba261b94313748e3416c2d443524aa4b2'
PINS = {'Package.swift', 'Package.resolved', 'Tests/Probes/FractionalReferencePlane/Package.swift'}
ALLOWED = BOUND | {RECORD, LEDGER, 'AGENTS.md', 'Scripts/conformance.sh',
    'Scripts/check_fractional_overlay.py', 'Scripts/Tests/test_check_fractional_overlay.py'} | PINS


def inventory_errors(paths):
    return [] if set(paths) <= ALLOWED else ['change outside fractional overlay inventory']


def pin_errors(before, after):
    return [] if OLD_CORE in before and after == before.replace(OLD_CORE, CORE) else ['Core pin adoption differs']


def contract_errors(source):
    required = ['try segmentation.reference.validate(reference)',
        'appearances.count <= maximumSelectedSegments', 'selected.insert(appearance.identifier).inserted',
        '!sum.overflow, sum.partialValue <= maximumRetainedPayloadBytes',
        'case .completeSource: assessment = nil', 'case .assessedVoxels(let mask): assessment = mask',
        'centre: Double(segment.maximum) / 2', 'width: Double(segment.maximum), function: .linearExact',
        'volume: segment.numerators', 'depthOffset: 0', 'meaning: segment.meaning, maximum: segment.maximum',
        'coordinateSpaceIdentity: reformat.prescription.coordinateSpaceIdentity',
        'convention: reformat.prescription.convention', 'coordinateSpaceIdentity: cpr.frames.coordinateSpaceIdentity',
        'convention: cpr.frames.convention', 'try Task.checkCancellation()']
    errors = ['missing fractional overlay invariant: ' + token for token in required if token not in source]
    for token in ['import Metal', 'import DICOM', '.storage.byte(', '.storedInteger(', 'fatalError(', 'try!']:
        if token in source:
            errors.append('Medical numerical/format/safety boundary differs: ' + token)
    return errors


def record_errors(record):
    valid = record.get('baseCommit') == BASE and set(record.get('sourceSHA256', {})) == BOUND
    valid = valid and record.get('coreOwnsRendering') is True
    valid = valid and record.get('verifiedCoreCommit') == CORE
    valid = valid and all(record.get(k) is False for k in ['acceptanceClaim', 'releaseClaim'])
    return [] if valid else ['fractional overlay claims differ']


def evaluate(root, replay=False):
    def git(*args):
        result = command(root, 'git', *args)
        if result.returncode: raise ValueError('Git input unavailable')
        return result.stdout
    git('merge-base', '--is-ancestor', BASE, 'HEAD')
    errors = inventory_errors(git('diff', '--name-only', BASE, '--').splitlines()
        + git('ls-files', '--others', '--exclude-standard').splitlines())
    if any(not (root / p).is_file() or (root / p).is_symlink() for p in ALLOWED):
        return errors + ['required regular file missing']
    before = lambda p: git('show', BASE + ':' + p)
    for path in PINS:
        errors += pin_errors(before(path), (root / path).read_text())
    if not (root / 'AGENTS.md').read_text().startswith(before('AGENTS.md')):
        errors.append('historical authority rewritten')
    prior = json.loads(before(LEDGER))
    ledger = json.loads((root / LEDGER).read_text())
    key = 'items' if 'items' in prior else 'entries'
    if ledger[key][:-1] != prior[key] or ledger[key][-1].get('id') != 'continuous-fractional-overlay':
        errors.append('reuse history differs')
    if dict(ledger, **{key: prior[key]}) != prior:
        errors.append('reuse metadata differs')
    if (root / 'Scripts/conformance.sh').read_text() != before('Scripts/conformance.sh').replace('check_fractional_segmentation', 'check_fractional_overlay'):
        errors.append('conformance routing differs')
    record = json.loads((root / RECORD).read_text())
    errors += record_errors(record)
    for path in BOUND:
        if hashlib.sha256((root / path).read_bytes()).hexdigest() != record['sourceSHA256'].get(path):
            errors.append('reviewed digest differs: ' + path)
    errors += contract_errors((root / SOURCE).read_text())
    if replay:
        with tempfile.TemporaryDirectory(prefix='medical-overlay-predecessor-', dir='/tmp') as directory:
            clone = Path(directory) / 'source'
            if command(root, 'git', 'clone', '--quiet', '--shared', '--dissociate', '--no-checkout', str(root), str(clone)).returncode:
                return errors + ['reference clone failed']
            if command(clone, 'git', 'checkout', '--quiet', '--detach', BASE).returncode:
                return errors + ['reference checkout failed']
            result = command(clone, 'sh', 'Scripts/conformance.sh')
            print(json.dumps({'reference': BASE, 'gate': 'conformance', 'exitCode': result.returncode}), flush=True)
            if result.returncode:
                print(result.stdout, result.stderr)
                errors.append('exact predecessor failed')
    return errors


if __name__ == '__main__':
    if sys.argv[1:] not in (['lint'], ['conformance']): raise SystemExit(2)
    try: errors = evaluate(ROOT, replay=sys.argv[1] == 'conformance')
    except (OSError, ValueError, KeyError) as error:
        print(json.dumps({'status': 'failed', 'reason': str(error)})); raise SystemExit(2)
    print(json.dumps({'gate': 'medical-fractional-overlay', 'errors': errors}))
    raise SystemExit(bool(errors))
