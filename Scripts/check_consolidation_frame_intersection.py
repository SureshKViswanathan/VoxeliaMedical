#!/usr/bin/env python3
# SPDX-License-Identifier: MIT
"""Source-bound Medical frame intersection delegated to exact verified Core."""
import hashlib
import json
from pathlib import Path
import re
import sys
import tempfile
sys.dont_write_bytecode = True
from check_consolidation_coordinates import command
ROOT = Path(__file__).resolve().parents[1]
BASE = '963c47f767b9de9ddb3525d1196c2514277039bb'
PREVIOUS_CORE = '7fe568f4af7204418189854ffb33c0622768ddaf'
CORE = '5622551f165f93ef8cf4b8f3046064058ee33790'
RECORD = 'Governance/CONSOLIDATION_FRAME_INTERSECTION.json'
SOURCE = 'Sources/VoxeliaMedical/MedicalImageFrameIntersection.swift'
GEOMETRY = 'Sources/VoxeliaMedical/MedicalImageFrameGeometry.swift'
TEST = 'Tests/VoxeliaMedicalTests/MedicalImageFrameIntersectionTests.swift'
SWIFT = {SOURCE, GEOMETRY, TEST}
ALLOWED = SWIFT | {'AGENTS.md', RECORD, 'Governance/REUSE_LEDGER.json', 'Package.swift', 'Package.resolved',
    'Scripts/conformance.sh', 'Scripts/check_consolidation_frame_intersection.py',
    'Scripts/Tests/test_check_consolidation_frame_intersection.py'}


def inventory_errors(paths):
    return [] if set(paths) <= ALLOWED else ['change outside frame intersection scope']


def record_errors(record):
    valid = record.get('baseCommit') == BASE and record.get('coreRevision') == CORE
    valid = valid and record.get('frameIntersectionsAdded') is True and set(record.get('sourceSHA256', {})) == SWIFT
    valid = valid and all(record.get(k) is False for k in ['sourceCopiedFromLegacy', 'inputProfileExpanded',
        'rendererAdded', 'samplingImplemented', 'intersectionKernelImplemented', 'acceptanceClaim',
        'releaseClaim', 'liveProductAdoptionClaim'])
    return [] if valid else ['frame intersection scope or qualification differs']


def manifest_errors(before, after):
    return [] if before.count(PREVIOUS_CORE) == 1 and after == before.replace(PREVIOUS_CORE, CORE) else [
        'manifest differs beyond exact Core alignment']


def lock_errors(before, after):
    expected = json.loads(json.dumps(before))
    matches = [pin for pin in expected['pins'] if pin['identity'] == 'voxeliacore']
    if len(matches) != 1 or matches[0]['state'] != {'revision': PREVIOUS_CORE}: return ['predecessor Core pin differs']
    matches[0]['state'] = {'revision': CORE}
    expected['originHash'] = after.get('originHash')
    return [] if expected == after and re.fullmatch(r'[a-f0-9]{64}', after.get('originHash', '')) else [
        'resolved graph differs beyond exact Core alignment']


def geometry_errors(before, after):
    token = '  private let projection: ScalarPlaneProjection\n'
    addition = '\n  public var columns: Int { projection.grid.columns }\n  public var rows: Int { projection.grid.rows }\n'
    return [] if before.count(token) == 1 and after == before.replace(token, token + addition) else [
        'existing frame geometry changed beyond read-only dimensions']


def source_errors(source):
    code = re.sub(r'(?m)//[^\n]*', '', source)
    errors = []
    if set(re.findall(r'(?m)^\s*import\s+(\w+)', code)) != {'VoxeliaCore', 'VoxeliaSpatial'}:
        errors.append('frame intersection dependency boundary differs')
    for token in ['DICOM', 'Metal', 'CGImage', 'Task', 'Unsafe', 'ScalarGridSampling', 'try!',
                  '.cross(', '.dot(', 'displayPixelAspectRatio', 'func clip(']:
        if token in code: errors.append('source interpretation, execution or duplicated kernel added: ' + token)
    for token in ['source.sourceFrameIdentity != target.sourceFrameIdentity',
                  'let sourceSpacing = source.pixelSpacing', 'let targetSpacing = target.pixelSpacing',
                  'let sourcePlane = source.patientPlane', 'let targetPlane = target.patientPlane',
                  'let sourceSpace = source.coordinateSpaceIdentity', 'let targetSpace = target.coordinateSpaceIdentity',
                  'sourceSpace == targetSpace', 'sourcePlane.convention == targetPlane.convention',
                  'source.columns > 1, source.rows > 1, target.columns > 1, target.rows > 1',
                  'Double(source.columns - 1) * sourceSpacing.columnMillimetres',
                  'Double(target.rows - 1) * targetSpacing.rowMillimetres',
                  'PlanarPatchIntersection.evaluate(source: sourcePatch, target: targetPatch, limits: limits)',
                  'geometry.location(at:', 'encoder.append(source.contentIdentity)', 'encoder.append(target.contentIdentity)',
                  'encoder.append(limits.minimumSineAngle)', 'encoder.append(limits.minimumSegmentLength)',
                  'encoder.append(limits.boundaryTolerance)', 'sourceGeometryIdentity: source.contentIdentity',
                  'targetGeometryIdentity: target.contentIdentity']:
        if token not in code: errors.append('frame intersection invariant missing: ' + token)
    return errors


def evaluate(root, replay=False):
    def git(*args):
        result = command(root, 'git', *args)
        if result.returncode: raise ValueError('Git input unavailable')
        return result.stdout
    git('merge-base', '--is-ancestor', BASE, 'HEAD')
    paths = git('diff', '--name-only', BASE, '--').splitlines() + git('ls-files', '--others', '--exclude-standard').splitlines()
    errors = inventory_errors(paths)
    if any(not (root/p).is_file() for p in ALLOWED): errors.append('required successor file missing')
    errors += manifest_errors(git('show', BASE + ':Package.swift'), (root/'Package.swift').read_text())
    errors += lock_errors(json.loads(git('show', BASE + ':Package.resolved')), json.loads((root/'Package.resolved').read_text()))
    errors += geometry_errors(git('show', BASE + ':' + GEOMETRY), (root/GEOMETRY).read_text())
    if not (root/'AGENTS.md').read_text().startswith(git('show', BASE + ':AGENTS.md')): errors.append('historical authority rewritten')
    old = json.loads(git('show', BASE + ':Governance/REUSE_LEDGER.json'))
    ledger = json.loads((root/'Governance/REUSE_LEDGER.json').read_text())
    entries = ledger.get('entries', [])
    if len(entries) != len(old['entries']) + 1 or entries[:-1] != old['entries'] or dict(ledger, entries=old['entries']) != old:
        errors.append('conceptual reuse history differs')
    elif entries[-1].get('id') != 'consolidation-frame-intersection' or entries[-1].get('copiedCode') is not False:
        errors.append('new conceptual reuse entry differs')
    expected = git('show', BASE + ':Scripts/conformance.sh').replace('check_consolidation_frame_probe.py', 'check_consolidation_frame_intersection.py')
    if (root/'Scripts/conformance.sh').read_text() != expected: errors.append('verification routing differs')
    record = json.loads((root/RECORD).read_text()); errors += record_errors(record)
    for path in SWIFT:
        if hashlib.sha256((root/path).read_bytes()).hexdigest() != record.get('sourceSHA256', {}).get(path):
            errors.append('reviewed intersection source digest differs: ' + path)
    errors += source_errors((root/SOURCE).read_text())
    if replay:
        with tempfile.TemporaryDirectory(prefix='medical-frame-intersection-predecessor-', dir='/tmp') as directory:
            clone = Path(directory)/'source'
            if command(root, 'git', 'clone', '--quiet', '--no-local', '--no-checkout', str(root), str(clone)).returncode:
                return errors + ['predecessor clone failed']
            if command(clone, 'git', 'checkout', '--quiet', '--detach', BASE).returncode: return errors + ['predecessor checkout failed']
            for args in [[sys.executable, 'Scripts/check_consolidation_frame_probe.py', 'conformance'],
                         [sys.executable, '-m', 'unittest', 'discover', '-s', 'Scripts/Tests',
                          '-p', 'test_check_consolidation_frame_probe.py']]:
                if command(clone, *args).returncode: errors.append('exact predecessor verification failed')
    return errors


if __name__ == '__main__':
    if sys.argv[1:] not in (['lint'], ['conformance']): raise SystemExit(2)
    try: errors = evaluate(ROOT, replay=sys.argv[1] == 'conformance')
    except (OSError, ValueError, KeyError) as error:
        print(json.dumps({'status': 'failed', 'reason': str(error)})); raise SystemExit(2)
    print(json.dumps({'gate': 'medical-frame-intersection', 'status': 'fail' if errors else 'pass', 'errors': errors}))
    raise SystemExit(bool(errors))
