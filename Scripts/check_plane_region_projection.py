#!/usr/bin/env python3
# SPDX-License-Identifier: MIT
"""Source-bound primitive projection delegation; no qualification claim."""
import hashlib
import json
from pathlib import Path
import sys
import tempfile
sys.dont_write_bytecode = True
from check_fractional_segmentation import command

ROOT = Path(__file__).resolve().parents[1]
BASE = '0a71693fd5c18884661e34f9bfc3f752df30400d'
SOURCE = 'Sources/VoxeliaMedical/MedicalPlaneRegionProjection.swift'
TEST = 'Tests/VoxeliaMedicalTests/MedicalPlaneRegionProjectionTests.swift'
RECORD = 'Governance/PLANE_REGION_PROJECTION.json'
LEDGER = 'Governance/REUSE_LEDGER.json'
BOUND = {SOURCE, TEST}
CORE = 'c6b9ff9db8f22cc2840e3648f68bb24d133f6688'
PINS = {'Package.swift', 'Package.resolved'}
ALLOWED = BOUND | {RECORD, LEDGER, 'AGENTS.md', 'Scripts/conformance.sh',
    'Scripts/check_plane_region_projection.py', 'Scripts/Tests/test_check_plane_region_projection.py'} | PINS


def inventory_errors(paths):
    return [] if set(paths) <= ALLOWED else ['change outside frame rectangle query inventory']


REQUIRED = {
    SOURCE: ['try Task.checkCancellation()',
        'reference == .imageFrame(frameIdentity: viewport.sourceFrameIdentity,',
        'geometryIdentity: viewport.sourceGeometry.contentIdentity)',
        'throw MedicalImageFrameRefusal.sourceMismatch',
        'shape.projected(in: viewport.mapping, maximumPointCount: maximumPointCount)',
        'projection.intersects(query, maximumPointCount: maximumPointCount)']
}


def contract_errors(sources):
    errors = []
    for path, required in REQUIRED.items():
        source = sources[path]
        errors += ['missing frame rectangle query invariant: ' + path + ': ' + token for token in required if token not in source]
        for token in ['import Metal', 'import DICOM', '.storage.byte(', '.storedInteger(', 'fatalError(', 'try!']:
            if token in source:
                errors.append('Medical numerical/format/safety boundary differs: ' + token)
    return errors


def record_errors(record):
    hashes = record.get('sourceSHA256')
    valid = record.get('baseCommit') == BASE and isinstance(hashes, dict) and set(hashes) == BOUND
    valid = valid and record.get('coreOwnsRegionProjection') is True
    valid = valid and record.get('verifiedCoreCommit') == CORE
    valid = valid and all(record.get(k) is False for k in ['acceptanceClaim', 'releaseClaim', 'productAdopted'])
    return [] if valid else ['frame rectangle query claims differ']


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
    if not (root / 'AGENTS.md').read_text().startswith(before('AGENTS.md')):
        errors.append('historical authority rewritten')
    for path in PINS:
        if (root / path).read_text() != before(path).replace('c4c9080d3ca014ccf16d2c771fe1db0cd9d71515', CORE):
            errors.append('dependency differs beyond verified Core pin: ' + path)
    prior = json.loads(before(LEDGER))
    ledger = json.loads((root / LEDGER).read_text())
    key = 'items' if 'items' in prior else 'entries'
    if ledger[key][:-1] != prior[key] or ledger[key][-1].get('id') != 'plane-region-projection':
        errors.append('reuse history differs')
    if dict(ledger, **{key: prior[key]}) != prior:
        errors.append('reuse metadata differs')
    if (root / 'Scripts/conformance.sh').read_text() != before('Scripts/conformance.sh').replace('check_image_frame_rectangle_query', 'check_plane_region_projection'):
        errors.append('conformance routing differs')
    record = json.loads((root / RECORD).read_text())
    errors += record_errors(record)
    for path in BOUND:
        if hashlib.sha256((root / path).read_bytes()).hexdigest() != record['sourceSHA256'].get(path):
            errors.append('reviewed digest differs: ' + path)
    errors += contract_errors({p: (root / p).read_text() for p in REQUIRED})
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
    print(json.dumps({'gate': 'medical-plane-region-projection', 'errors': errors}))
    raise SystemExit(bool(errors))
