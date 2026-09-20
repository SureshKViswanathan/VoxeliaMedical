#!/usr/bin/env python3
# SPDX-License-Identifier: MIT
"""Source-bound brush planning over verified Core; exact historical predecessor replay."""
import hashlib
import json
from pathlib import Path
import subprocess
import sys
import tempfile
sys.dont_write_bytecode = True
from check_consolidation_coordinates import command

ROOT = Path(__file__).resolve().parents[1]
BASE = '1eb3da5978efd38e7f2c30917d888dbf21a74dd9'
OLD_CORE = '0ec2fa544543463ee4ebc618226090dfb3b9a631'
CORE = '946899c9106545183c7494f56ff1a6af66574ffe'
SOURCE = 'Sources/VoxeliaMedical/MedicalSegmentationBrushPlan.swift'
TEST = 'Tests/VoxeliaMedicalTests/MedicalSegmentationBrushTests.swift'
RECORD = 'Governance/CONSOLIDATION_BRUSH.json'
LEDGER = 'Governance/REUSE_LEDGER.json'
BOUND = {SOURCE, TEST}
ALLOWED = BOUND | {RECORD, LEDGER, 'AGENTS.md', 'Package.swift', 'Package.resolved',
    'Scripts/conformance.sh', 'Scripts/check_consolidation_brush.py',
    'Scripts/Tests/test_check_consolidation_brush.py'}


def inventory_errors(paths):
    return [] if set(paths) <= ALLOWED else ['change outside additive Medical brush inventory']


def source_errors(source):
    required = ['try Task.checkCancellation()', 'points.count <= limits.maximumPoints',
        'maximumPoints <= Int.max / MemoryLayout<FinitePoint2D>.stride',
        'maximumTests >= 0, maximumEdits >= 0, maximumEditBytes >= 0',
        'maximumEdits <= maximumEditBytes / MemoryLayout<VoxelMembershipEdit>.stride',
        'slab.mode == .slice, slab.thicknessMM == 0',
        'depthMM.isFinite, depthMM >= 0, depthMM == 0 || depthMM / 2 > 0',
        'try segment.reference.validate(reference)',
        'try source.field.requireSourceVolume().geometry', 'segment.mask.geometry == geometry',
        'try imageGeometry.measurementLocation(at: point, in: prescription, slab: slab)',
        'retainedPathBytes = points.count * MemoryLayout<FinitePoint2D>.stride',
        'physical.reserveCapacity(points.count)',
        'point.x * prescription.grid.columnSpacing', 'point.y * prescription.grid.rowSpacing',
        'stroke = try .init(frame: prescription.grid.frame, points: physical,',
        'radius: radiusMM, halfDepth: depthMM / 2, maximumPointCount: limits.maximumPoints)',
        'coverage = segment.coverage', 'try stroke.assignments(in: geometry, included: included,',
        'maximumTests: limits.maximumTests, maximumEdits: limits.maximumEdits)',
        'if included, case .assessedVoxels(let assessment) = coverage',
        'try assessment.contains(x: edit.voxel.x, y: edit.voxel.y, z: edit.voxel.z)',
        'throw MedicalSegmentationRefusal.selectionOutsideCoverage']
    return ['Medical brush boundary missing: ' + token for token in required if token not in source]


def record_errors(record):
    valid = record.get('baseCommit') == BASE and record.get('coreRevision') == CORE
    valid = valid and set(record.get('sourceSHA256', {})) == BOUND
    valid = valid and all(record.get(key) is True for key in ['sourceBoundBrush', 'explicitAssessment', 'coreOwnedRasterization'])
    valid = valid and all(record.get(key) is False for key in ['inputProfileExpanded', 'acceptanceClaim', 'releaseClaim'])
    return [] if valid else ['Medical brush ownership or claims differ']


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
    if (ledger[key][:-1] != prior[key] or ledger[key][-1].get('id') != 'source-bound-brush-planning'
            or dict(ledger, **{key: prior[key]}) != prior):
        errors.append('reuse history differs')
    if not (root / 'AGENTS.md').read_text().startswith(before('AGENTS.md')):
        errors.append('historical authority rewritten')
    expected = before('Scripts/conformance.sh').replace('check_consolidation_mask_editing',
                                                       'check_consolidation_brush')
    if (root / 'Scripts/conformance.sh').read_text() != expected:
        errors.append('conformance routing differs')
    record = json.loads((root / RECORD).read_text())
    errors += record_errors(record) + source_errors((root / SOURCE).read_text())
    for path in BOUND:
        if hashlib.sha256((root / path).read_bytes()).hexdigest() != record.get('sourceSHA256', {}).get(path):
            errors.append('reviewed source digest differs: ' + path)
    if replay:
        with tempfile.TemporaryDirectory(prefix='medical-brush-predecessor-', dir='/tmp') as directory:
            clone = Path(directory) / 'source'
            if command(root, 'git', 'clone', '--quiet', '--no-local', '--no-checkout', str(root), str(clone)).returncode:
                return errors + ['predecessor clone failed']
            if command(clone, 'git', 'checkout', '--quiet', '--detach', BASE).returncode:
                return errors + ['predecessor checkout failed']
            result = command(clone, 'sh', 'Scripts/conformance.sh')
            print(json.dumps({'reference': BASE, 'gate': 'conformance', 'exitCode': result.returncode}), flush=True)
            if result.returncode: errors.append('exact predecessor verification failed')
    return errors


if __name__ == '__main__':
    if sys.argv[1:] not in (['lint'], ['conformance']): raise SystemExit(2)
    try: errors = evaluate(ROOT, sys.argv[1] == 'conformance')
    except (OSError, ValueError, KeyError, subprocess.SubprocessError) as error:
        print(json.dumps({'status': 'failed', 'reason': str(error)})); raise SystemExit(2)
    print(json.dumps({'gate': 'medical-brush', 'status': 'fail' if errors else 'pass', 'errors': errors}))
    raise SystemExit(bool(errors))
