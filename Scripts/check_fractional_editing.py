#!/usr/bin/env python3
# SPDX-License-Identifier: MIT
"""Source-bound exact fractional revision delegation; no qualification claim."""
import hashlib
import json
from pathlib import Path
import sys
import tempfile
sys.dont_write_bytecode = True
from check_fractional_segmentation import command

ROOT = Path(__file__).resolve().parents[1]
BASE = 'fc08e37674d1e81eb9dcb4e6fe7b30b6ee400db4'
SOURCE = 'Sources/VoxeliaMedical/MedicalFractionalSegmentationEditingPlan.swift'
TEST = 'Tests/VoxeliaMedicalTests/MedicalFractionalEditingTests.swift'
RECORD = 'Governance/FRACTIONAL_EDITING.json'
LEDGER = 'Governance/REUSE_LEDGER.json'
COPY = 'Sources/VoxeliaMedical/MedicalFractionalSegmentationPlaneCopyPlan.swift'
BOUND = {SOURCE, COPY, TEST}
OLD_CORE = '0b01337ed862810216f34de42572b24577314532'
CORE = 'acf0def81579f3c4dcbf89c4381e7b056c672073'
PINS = {'Package.swift', 'Package.resolved', 'Tests/Probes/FractionalReferencePlane/Package.swift'}
ALLOWED = BOUND | {RECORD, LEDGER, 'AGENTS.md', 'Scripts/conformance.sh',
    'Scripts/check_fractional_editing.py', 'Scripts/Tests/test_check_fractional_editing.py'} | PINS


def inventory_errors(paths):
    return [] if set(paths) <= ALLOWED else ['change outside fractional editing inventory']


def pin_errors(before, after):
    return [] if OLD_CORE in before and after == before.replace(OLD_CORE, CORE) else ['Core pin adoption differs']


REQUIRED = {
    SOURCE: ["try segment.reference.validate(.init(source: source))","segment.numerators.geometry == geometry","geometry.dimensions.voxelCount <= maximumValidationVoxels","edits.count <= maximumEdits","UInt16(edit.value) <= segment.maximum","let coverage = coverage ?? segment.coverage","guard assessed else","addingReportingOverflow(assessmentBytes)","additional <= maximumAdditionalPayloadBytes","segment.numerators.applying(edits","encoder.append(numerators.sourceIdentity.digest)","meaning: segment.meaning","maximum: segment.maximum","try Task.checkCancellation()"],
    COPY: ["try segment.reference.validate(.init(source: source))","segment.numerators.geometry == geometry","geometry.dimensions.voxelCount <= maximumValidationVoxels","segment.retainedPayloadBytes <= maximumRetainedPayloadBytes","additional <= maximumAdditionalPayloadBytes","maximumAssignmentsPerField = maximumVoxelAssignments / copies","segment.numerators.copyingPlane(request","coverage = .assessedVoxels(try mask.copyingPlane(copy","encoder.append(numerators.sourceIdentity.digest)","meaning: segment.meaning","maximum: segment.maximum","try Task.checkCancellation()"]
}


def contract_errors(sources):
    errors = []
    for path, required in REQUIRED.items():
        source = sources[path]
        errors += ['missing fractional edit invariant: ' + path + ': ' + token for token in required if token not in source]
        for token in ['import Metal', 'import DICOM', '.storage.byte(', '.storedInteger(', 'fatalError(', 'try!']:
            if token in source:
                errors.append('Medical numerical/format/safety boundary differs: ' + token)
    return errors


def record_errors(record):
    hashes = record.get('sourceSHA256')
    valid = record.get('baseCommit') == BASE and isinstance(hashes, dict) and set(hashes) == BOUND
    valid = valid and record.get('coreOwnsEditing') is True
    valid = valid and record.get('verifiedCoreCommit') == CORE
    valid = valid and all(record.get(k) is False for k in ['acceptanceClaim', 'releaseClaim'])
    return [] if valid else ['fractional editing claims differ']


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
    if ledger[key][:-1] != prior[key] or ledger[key][-1].get('id') != 'fractional-value-editing':
        errors.append('reuse history differs')
    if dict(ledger, **{key: prior[key]}) != prior:
        errors.append('reuse metadata differs')
    if (root / 'Scripts/conformance.sh').read_text() != before('Scripts/conformance.sh').replace('check_mixed_overlay', 'check_fractional_editing'):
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
    print(json.dumps({'gate': 'medical-fractional-editing', 'errors': errors}))
    raise SystemExit(bool(errors))
