#!/usr/bin/env python3
# SPDX-License-Identifier: MIT
"""Source-bound Medical reference planes over the verified generic Core stack."""
import json
import os
import re
import subprocess
import sys
import tempfile
from pathlib import Path

sys.dont_write_bytecode = True
os.environ['PYTHONDONTWRITEBYTECODE'] = '1'
from check_consolidation_scalar_stage_alignment import command

ROOT = Path(__file__).resolve().parents[1]
BASE = '74b094542d94defa0b8c5446028790f6d18f5093'
PREVIOUS_CORE = '8bd2c9b7dcaac5d8f73902d5219b15a4b66e650e'
CORE = '0556ca1f1b4f0f66407c36aea8d7136016b72e3f'
SOURCE = 'Sources/VoxeliaMedical/MedicalReferencePlaneStack.swift'
REFORMAT = 'Sources/VoxeliaMedical/MedicalReformatPlan.swift'
RECORD = 'Governance/CONSOLIDATION_REFERENCE_PLANES.json'
ALLOWED = {'AGENTS.md', 'Package.swift', 'Package.resolved', 'Scripts/conformance.sh', SOURCE, REFORMAT, RECORD,
           'Tests/VoxeliaMedicalTests/MedicalReferencePlaneStackTests.swift',
           'Scripts/check_consolidation_reference_planes.py', 'Scripts/Tests/test_check_consolidation_reference_planes.py'}


def source_errors(source):
    errors = []
    code = re.sub(r'(?m)//[^\n]*', '', source)
    if set(re.findall(r'(?m)^\s*import\s+(\w+)', code)) != {'VoxeliaCore', 'VoxeliaImaging', 'VoxeliaSpatial'}:
        errors.append('reference-plane imports cross the Medical boundary')
    for token in ['VoxelSpacing3D(x: maximumInPlaneSpacingMM, y: maximumInPlaneSpacingMM,',
                  'VolumeDimensions(x: maximumColumns, y: maximumRows, z: maximumPlanes)',
                  'source.field.requireSourceVolume()', 'MedicalPlanePrescription.radiologicalFrame(orientation,',
                  'ScalarVolumePlaneStack(geometry: original.geometry, frame: frame,',
                  'maximumSpacing: sampling.coreSpacing, maximumCounts: sampling.maximumCounts)',
                  'sourceFieldIdentity = source.field.fieldIdentity', 'coordinateSpaceIdentity = source.coordinateSpaceIdentity',
                  'convention = source.convention', 'encoder.append(sourceFieldIdentity)',
                  'encoder.append(geometry.contentIdentity)', 'encoder.append(coordinateSpaceIdentity.digest)',
                  'encoder.append(convention.identifier.rawValue)', 'encoder.append(convention.positiveX.rawValue)',
                  'encoder.append(convention.positiveY.rawValue)', 'encoder.append(convention.positiveZ.rawValue)',
                  'encoder.append(orientation.rawValue)', 'MedicalPlanePrescription(grid: geometry.grid(at: index),',
                  'coordinateSpaceIdentity: coordinateSpaceIdentity, convention: convention)']:
        if token not in code: errors.append('source/framing applicability missing: ' + token)
    for token in ['DICOM', 'OneRender', 'CGImage', 'Metal', 'Task', 'ScalarGridSampling.execute',
                  'storedInteger(', 'min(', 'max(', 'sin(', 'cos(', 'scaled(by:', 'AffineTransform3D(']:
        if token in code: errors.append('interpretation/execution/geometry duplication in Medical: ' + token)
    return errors


def reformat_errors(before, after):
    anchor = '      convention: MedicalCoordinateConvention) throws -> Self {\n'
    inserted = '''    let frame = try radiologicalFrame(orientation, origin: firstCenter, convention: convention)
    return try Self(grid: ScalarSamplingGrid(frame: frame, columns: columns, rows: rows,
        columnSpacing: columnSpacingMM, rowSpacing: rowSpacingMM),
        coordinateSpaceIdentity: coordinateSpaceIdentity, convention: convention)
  }

  /// The same radiological axes used by explicit planes, without selecting a
  /// field of view, sampling density, source or active position.
  public static func radiologicalFrame(_ orientation: MedicalReferenceOrientation,
      origin: FinitePoint3D, convention: MedicalCoordinateConvention) throws -> CartesianFrame3D {
'''
    old_return = '''    return try Self(grid: ScalarSamplingGrid(frame: frame, columns: columns, rows: rows,
        columnSpacing: columnSpacingMM, rowSpacing: rowSpacingMM),
        coordinateSpaceIdentity: coordinateSpaceIdentity, convention: convention)
'''
    if before.count(anchor) != 1 or before.count(old_return) != 1:
        return ['predecessor radiological frame extraction input differs']
    expected = before.replace(old_return, '').replace(anchor, anchor + inserted).replace(
        'let frame = try CartesianFrame3D(origin: firstCenter,', 'return try CartesianFrame3D(origin: origin,')
    return [] if after == expected else ['existing reformat changed beyond exact radiological frame extraction']


def manifest_errors(before, after):
    return [] if before.count(PREVIOUS_CORE) == 1 and after == before.replace(PREVIOUS_CORE, CORE) else [
        'manifest differs beyond exact verified Core revision']


def lock_errors(before, after):
    pins = json.loads(json.dumps(before['pins']))
    matches = [p for p in pins if p['identity'] == 'voxeliacore']
    if len(matches) != 1 or matches[0]['state'] != {'revision': PREVIOUS_CORE}:
        return ['predecessor Core lock differs']
    matches[0]['state'] = {'revision': CORE}
    if after.get('pins') != pins or after.get('version') != before['version'] or set(after) != set(before):
        return ['resolved graph differs beyond Core reference-plane revision']
    return []


def record_errors(record):
    if record.get('baseCommit') != BASE or record.get('coreRevision') != CORE or any(
            record.get(key) is not False for key in ['sourceCopiedFromLegacy', 'activeSelectionMade',
                                                    'acceptanceClaim', 'releaseClaim', 'liveProductAdoptionClaim']):
        return ['Medical reference-plane scope record differs']
    return []


def evaluate(root, replay=False):
    errors = []
    if command(root, 'git', 'merge-base', '--is-ancestor', BASE, 'HEAD').returncode:
        errors.append('Medical predecessor not retained')
    delta = command(root, 'git', 'diff', '--name-status', BASE, '--')
    untracked = command(root, 'git', 'ls-files', '--others', '--exclude-standard')
    if delta.returncode or untracked.returncode: return ['change inventory unavailable']
    for line in delta.stdout.splitlines():
        parts = line.split('\t')
        if len(parts) != 2 or parts[0] not in {'A', 'M'} or parts[1] not in ALLOWED:
            errors.append('reference-plane scope exceeded or historical authority changed')
    if set(untracked.stdout.splitlines()) - ALLOWED: errors.append('unadmitted successor file')
    if any(not (root / path).is_file() for path in ALLOWED): errors.append('required successor file missing')
    def before(path):
        result = command(root, 'git', 'show', BASE + ':' + path)
        if result.returncode: raise ValueError('missing predecessor: ' + path)
        return result.stdout
    errors.extend(manifest_errors(before('Package.swift'), (root / 'Package.swift').read_text()))
    errors.extend(lock_errors(json.loads(before('Package.resolved')), json.loads((root / 'Package.resolved').read_text())))
    if not (root / 'AGENTS.md').read_text().startswith(before('AGENTS.md')):
        errors.append('historical authority rewritten')
    expected_script = before('Scripts/conformance.sh').replace('check_consolidation_viewport.py',
                                                              'check_consolidation_reference_planes.py')
    if (root / 'Scripts/conformance.sh').read_text() != expected_script:
        errors.append('verification entrypoint changed beyond routing')
    sources = command(root, 'git', 'ls-tree', '-r', '--name-only', BASE, 'Sources')
    if sources.returncode or set(sources.stdout.splitlines()) | {SOURCE} != {
            str(p.relative_to(root)) for p in (root / 'Sources').rglob('*') if p.is_file()}:
        errors.append('actual source inventory differs')
    errors.extend(reformat_errors(before(REFORMAT), (root / REFORMAT).read_text()))
    errors.extend(source_errors((root / SOURCE).read_text()))
    errors.extend(record_errors(json.loads((root / RECORD).read_text())))
    if replay:
        with tempfile.TemporaryDirectory(prefix='medical-reference-predecessor-', dir='/tmp') as directory:
            clone = Path(directory) / 'source'
            if command(root, 'git', 'clone', '--quiet', '--no-local', '--no-checkout', str(root), str(clone)).returncode:
                return errors + ['predecessor clone failed']
            if command(clone, 'git', 'checkout', '--quiet', '--detach', BASE).returncode:
                return errors + ['predecessor checkout failed']
            for args in [[sys.executable, 'Scripts/check_consolidation_viewport.py', 'conformance'],
                         [sys.executable, '-m', 'unittest', 'discover', '-s', 'Scripts/Tests',
                          '-p', 'test_check_consolidation_viewport.py']]:
                result = command(clone, *args)
                print(json.dumps({'predecessor': BASE, 'command': args, 'exitCode': result.returncode}), flush=True)
                if result.returncode: errors.append('exact predecessor verification failed')
    return errors


def main():
    if sys.argv[1:] not in (['lint'], ['conformance']): return 2
    try: errors = evaluate(ROOT, replay=sys.argv[1] == 'conformance')
    except (OSError, ValueError, KeyError, subprocess.TimeoutExpired) as error:
        print(json.dumps({'status': 'failed', 'reason': str(error)})); return 2
    print(json.dumps({'gate': 'medical-reference-planes', 'status': 'fail' if errors else 'pass',
                      'errors': errors, 'coreRevision': CORE}))
    return int(bool(errors))


if __name__ == '__main__': raise SystemExit(main())
