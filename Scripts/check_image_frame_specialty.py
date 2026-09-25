#!/usr/bin/env python3
# SPDX-License-Identifier: MIT
"""Source-bound path and endplate measurement delegation; no qualification claim."""
import hashlib
import json
from pathlib import Path
import sys
import tempfile
sys.dont_write_bytecode = True
from check_fractional_segmentation import command

ROOT = Path(__file__).resolve().parents[1]
BASE = 'e7d293efc0694e4fec3897f873a3be492db851e9'
SOURCE = 'Sources/VoxeliaMedical/MedicalImageFrameGeometry.swift'
TEST = 'Tests/VoxeliaMedicalTests/MedicalImageFrameSpecialtyTests.swift'
RECORD = 'Governance/IMAGE_FRAME_SPECIALTY.json'
LEDGER = 'Governance/REUSE_LEDGER.json'
RESULTS = 'Sources/VoxeliaMedical/MedicalImageFrameSpecialtyResults.swift'
BOUND = {SOURCE, RESULTS, TEST}
CORE = 'de85468e1436d4521af70b1b4916bb239fe05bb4'
PINS = set()
ALLOWED = BOUND | {RECORD, LEDGER, 'AGENTS.md', 'Scripts/conformance.sh',
    'Scripts/check_image_frame_specialty.py', 'Scripts/Tests/test_check_image_frame_specialty.py'} | PINS


def inventory_errors(paths):
    return [] if set(paths) <= ALLOWED else ['change outside frame path inventory']


REQUIRED = {
    SOURCE: ['public func dynamicAngle(', 'let primary = try cobbAngle(',
        '360 - primary.measurement.value', 'public func axisGuide(', 'corners.count == 4',
        'try SimplePolygon2D(vertices: corners.map', '.stations(count: 3, maximumStationCount: 3)',
        'public func perpendicularLines(', 'try validate(point)', 'guard let spacing = pixelSpacing else',
        'spacing.rowMillimetres > 0, spacing.columnMillimetres > 0',
        'try ScalarPlaneProjection(grid:', 'baseline.planePosition(of: point).pixel.x',
        'baseline.worldPosition(at:', 'standardUncertainty: standardUncertaintyMM',
        'try Task.checkCancellation()'],
    RESULTS: ['public struct MedicalImageFrameAxisGuide', 'public struct MedicalImageFrameDynamicAngle',
        'public struct MedicalImageFramePerpendicularLines', 'public let geometryIdentity: VoxeliaDigest']
}


def contract_errors(sources):
    errors = []
    for path, required in REQUIRED.items():
        source = sources[path]
        errors += ['missing frame path invariant: ' + path + ': ' + token for token in required if token not in source]
        for token in ['import Metal', 'import DICOM', '.storage.byte(', '.storedInteger(', 'fatalError(', 'try!']:
            if token in source:
                errors.append('Medical numerical/format/safety boundary differs: ' + token)
    return errors


def record_errors(record):
    hashes = record.get('sourceSHA256')
    valid = record.get('baseCommit') == BASE and isinstance(hashes, dict) and set(hashes) == BOUND
    valid = valid and record.get('coreOwnsConstructionGeometry') is True
    valid = valid and record.get('verifiedCoreCommit') == CORE
    valid = valid and all(record.get(k) is False for k in ['acceptanceClaim', 'releaseClaim', 'productAdopted'])
    return [] if valid else ['frame path claims differ']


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
    if not (root / SOURCE).read_text().startswith(before(SOURCE)):
        errors.append('historical frame geometry rewritten')
    prior = json.loads(before(LEDGER))
    ledger = json.loads((root / LEDGER).read_text())
    key = 'items' if 'items' in prior else 'entries'
    if ledger[key][:-1] != prior[key] or ledger[key][-1].get('id') != 'image-frame-specialty':
        errors.append('reuse history differs')
    if dict(ledger, **{key: prior[key]}) != prior:
        errors.append('reuse metadata differs')
    if (root / 'Scripts/conformance.sh').read_text() != before('Scripts/conformance.sh').replace('check_image_frame_path_measurements', 'check_image_frame_specialty'):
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
    print(json.dumps({'gate': 'medical-frame-path', 'errors': errors}))
    raise SystemExit(bool(errors))
