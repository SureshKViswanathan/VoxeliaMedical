#!/usr/bin/env python3
# SPDX-License-Identifier: MIT
"""Source-bound plane copying over verified Core; exact historical predecessor replay."""
import hashlib
import json
from pathlib import Path
import subprocess
import sys
import tempfile
sys.dont_write_bytecode = True
from check_consolidation_coordinates import command

ROOT = Path(__file__).resolve().parents[1]
BASE = '1a272ef3f0d08f18a084fde661945aa626b1e6a0'
OLD_CORE = '946899c9106545183c7494f56ff1a6af66574ffe'
CORE = '684875bd08ee6b43293428e710f3016eeb551a73'
SOURCE = 'Sources/VoxeliaMedical/MedicalSegmentationPlaneCopyPlan.swift'
TEST = 'Tests/VoxeliaMedicalTests/MedicalSegmentationPlaneCopyTests.swift'
RECORD = 'Governance/CONSOLIDATION_PLANE_COPY.json'
LEDGER = 'Governance/REUSE_LEDGER.json'
BOUND = {SOURCE, TEST}
ALLOWED = BOUND | {RECORD, LEDGER, 'AGENTS.md', 'Package.swift', 'Package.resolved',
    'Scripts/conformance.sh', 'Scripts/check_consolidation_plane_copy.py',
    'Scripts/Tests/test_check_consolidation_plane_copy.py'}


def inventory_errors(paths):
    return [] if set(paths) <= ALLOWED else ['change outside additive Medical plane-copy inventory']


def source_errors(source):
    required = ['try Task.checkCancellation()',
        'maximumPlanes >= 0, maximumVoxelAssignments >= 0',
        'maximumAdditionalMaskBytes >= 0, maximumRetainedMaskBytes >= 0',
        'request.destinationIndices.count <= maximumPlanes',
        'try segment.reference.validate(.init(source: source))',
        'try source.field.requireSourceVolume().geometry', 'segment.mask.geometry == geometry',
        'assessment.geometry == geometry', 'segment.retainedMaskBytes <= maximumRetainedMaskBytes',
        'segment.mask.storage.count.multipliedReportingOverflow(',
        'request.destinationIndices.isEmpty ? 0 : copies',
        'output.partialValue.addingReportingOverflow(validation)',
        '!output.overflow, !additional.overflow',
        'additional.partialValue <= maximumAdditionalMaskBytes',
        'maximumAssignmentsPerMask = maximumVoxelAssignments / copies',
        'encoder.append(segment.contentIdentity)', 'encoder.append(provenanceIdentity.digest)',
        'try segment.mask.copyingPlane(request, maximumPlanes: maximumPlanes,',
        'try assessment.copyingPlane(request, maximumPlanes: maximumPlanes,',
        'maximumVoxelAssignments: maximumAssignmentsPerMask',
        'maximumValidationBytes: validationBytes']
    errors = ['Medical plane-copy boundary missing: ' + token for token in required if token not in source]
    for token in ['import AppKit', 'import SwiftUI', 'storage.byte(', 'VoxelMembershipEdit(']:
        if token in source:
            errors.append('non-Medical responsibility: ' + token)
    return errors


def record_errors(record):
    valid = record.get('baseCommit') == BASE and record.get('coreRevision') == CORE
    valid = valid and set(record.get('sourceSHA256', {})) == BOUND
    valid = valid and all(record.get(key) is True for key in ['sourceBoundPlaneCopy', 'explicitAssessment', 'coreOwnedCopying'])
    valid = valid and all(record.get(key) is False for key in ['inputProfileExpanded', 'acceptanceClaim', 'releaseClaim'])
    return [] if valid else ['Medical plane-copy ownership or claims differ']


def evaluate(root, replay=False):
    def git(*args):
        result = command(root, 'git', *args)
        if result.returncode: raise ValueError('Git reference unavailable')
        return result.stdout
    git('merge-base', '--is-ancestor', BASE, 'HEAD')
    errors = inventory_errors(git('diff', '--name-only', BASE, '--').splitlines()
                              + git('ls-files', '--others', '--exclude-standard').splitlines())
    if any(not (root / path).is_file() or (root / path).is_symlink() for path in ALLOWED):
        errors.append('required regular file missing')
    before = lambda path: git('show', BASE + ':' + path)
    if (root / 'Package.swift').read_text() != before('Package.swift').replace(OLD_CORE, CORE):
        errors.append('manifest differs beyond verified Core pin')
    previous = json.loads(before('Package.resolved'))
    current = json.loads((root / 'Package.resolved').read_text())
    pins = json.loads(json.dumps(previous['pins']).replace(OLD_CORE, CORE))
    if current.get('pins') != pins or current.get('version') != previous['version'] or set(current) != set(previous):
        errors.append('resolved dependency graph differs')
    prior = json.loads(before(LEDGER))
    ledger = json.loads((root / LEDGER).read_text())
    key = 'items'
    if key not in prior: key = 'entries'
    if (ledger[key][:-1] != prior[key] or ledger[key][-1].get('id') != 'source-bound-plane-copy'
            or dict(ledger, **{key: prior[key]}) != prior):
        errors.append('reuse history differs')
    if not (root / 'AGENTS.md').read_text().startswith(before('AGENTS.md')):
        errors.append('historical authority rewritten')
    expected = before('Scripts/conformance.sh').replace('check_consolidation_brush',
                                                       'check_consolidation_plane_copy')
    if (root / 'Scripts/conformance.sh').read_text() != expected:
        errors.append('conformance routing differs')
    record = json.loads((root / RECORD).read_text())
    errors += record_errors(record) + source_errors((root / SOURCE).read_text())
    for path in BOUND:
        if hashlib.sha256((root / path).read_bytes()).hexdigest() != record.get('sourceSHA256', {}).get(path):
            errors.append('reviewed source digest differs: ' + path)
    if replay:
        with tempfile.TemporaryDirectory(prefix='medical-plane-copy-predecessor-', dir='/tmp') as directory:
            clone = Path(directory) / 'source'
            if command(root, 'git', 'clone', '--quiet', '--no-local', '--no-checkout', str(root), str(clone)).returncode:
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
    except (OSError, ValueError, KeyError, subprocess.SubprocessError) as error:
        print(json.dumps({'status': 'failed', 'reason': str(error)})); raise SystemExit(2)
    print(json.dumps({'gate': 'medical-plane-copy', 'status': 'fail' if errors else 'pass', 'errors': errors}))
    raise SystemExit(bool(errors))
