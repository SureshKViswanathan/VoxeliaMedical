#!/usr/bin/env python3
# SPDX-License-Identifier: MIT
"""Additive source-bound angle Medical planning with predecessor replay."""
import hashlib
import json
import re
import sys
import tempfile
from pathlib import Path
sys.dont_write_bytecode = True
from check_consolidation_coordinates import command
ROOT = Path(__file__).resolve().parents[1]
BASE = '980d138e9a93dd1f8851038f1df8d87970c20321'
CORE = '57791bd7d05c06d83c324c017a807d2332b3239e'
SOURCE = 'Sources/VoxeliaMedical/MedicalAngleMeasurement.swift'
TEST = 'Tests/VoxeliaMedicalTests/MedicalAngleMeasurementTests.swift'
RECORD = 'Governance/CONSOLIDATION_ANGLE.json'
GEOMETRIES = ['Sources/VoxeliaMedical/MedicalImageGeometry.swift', 'Sources/VoxeliaMedical/MedicalImageFrameGeometry.swift']
SWIFT = {SOURCE, TEST, *GEOMETRIES}
ALLOWED = SWIFT | {'Package.swift', 'Package.resolved', RECORD, 'AGENTS.md', 'Governance/REUSE_LEDGER.json',
           'Scripts/conformance.sh', 'Scripts/check_consolidation_angle.py',
           'Scripts/Tests/test_check_consolidation_angle.py'}


def inventory_errors(paths):
    return [] if set(paths) <= ALLOWED else ['change outside additive angle scope']


def source_errors(source):
    code = re.sub(r'(?m)//[^\n]*', '', source)
    compact = re.sub(r'\s+', '', code)
    required = ['importVoxeliaSpatial', 'vertex.displacement(to:start)', 'vertex.displacement(to:end)',
                'first.angleRadians(to:second)', 'radians*(180/Double.pi)',
                'standardUncertainty:standardUncertaintyDegrees,unit:.degree']
    forbidden = ['DICOM', 'OneRender', 'Metal', 'Task', 'UnsafePointer', 'atan2', 'acos']
    return [] if all(x in compact for x in required) and not any(x in compact for x in forbidden) else [
        'Core angle delegation, uncertainty or Medical units differ']


def geometry_errors(extension, frame):
    compact = re.sub(r'\s+', '', re.sub(r'(?m)//[^\n]*', '', extension))
    tokens = ['tryvalidate(start)', 'tryvalidate(vertex)', 'tryvalidate(end)',
              'MedicalMeasurementAlgorithms.angle(', 'standardUncertaintyDegrees:standardUncertaintyDegrees']
    if frame:
        tokens += ['guardletpixelSpacingelse', 'metricPoint(start.pixel)', 'metricPoint(vertex.pixel)',
                   'metricPoint(end.pixel)', 'calibration:pixelSpacing.calibration', 'sourceFrameIdentity:sourceFrameIdentity']
    else:
        tokens += ['from:start.position,at:vertex.position', 'to:end.position']
    return [] if all(x in compact for x in tokens) else ['source applicability or metric geometry differs']


def record_errors(record):
    valid = record.get('baseCommit') == BASE and record.get('coreRevision') == CORE
    valid = valid and set(record.get('sourceSHA256', {})) == SWIFT
    valid = valid and all(record.get(key) is False for key in
        ['copiedLegacyCode', 'rendererAdded', 'samplerAdded', 'acceptanceClaim', 'releaseClaim', 'productAdopted'])
    return [] if valid else ['scope or qualification claim changed']


def evaluate(root, replay=False):
    def git(*args):
        result = command(root, 'git', *args)
        if result.returncode: raise ValueError('git evidence unavailable')
        return result.stdout
    errors = inventory_errors(git('diff', '--name-only', BASE, '--').splitlines()
                              + git('ls-files', '--others', '--exclude-standard').splitlines())
    if command(root, 'git', 'merge-base', '--is-ancestor', BASE, 'HEAD').returncode:
        errors.append('predecessor unavailable')
    if not (root/'AGENTS.md').read_text().startswith(git('show', BASE + ':AGENTS.md')):
        errors.append('prior authority rewritten')
    before = json.loads(git('show', BASE + ':Governance/REUSE_LEDGER.json'))
    after = json.loads((root/'Governance/REUSE_LEDGER.json').read_text())
    entries = after.get('entries', [])
    if entries[:-1] != before['entries'] or len(entries) != len(before['entries']) + 1:
        errors.append('historical reuse ledger rewritten')
    else:
        baseline = dict(after, entries=entries[:-1])
        if baseline != before or entries[-1].get('copiedCode') is not False:
            errors.append('reuse authority differs')
    expected = git('show', BASE + ':Scripts/conformance.sh').replace(
        'check_consolidation_full_depth.py', 'check_consolidation_angle.py')
    if (root/'Scripts/conformance.sh').read_text() != expected: errors.append('gate routing differs')
    record = json.loads((root/RECORD).read_text())
    errors += record_errors(record)
    previous_core = '5622551f165f93ef8cf4b8f3046064058ee33790'
    expected_manifest = git('show', BASE + ':Package.swift').replace(previous_core, CORE)
    if (root/'Package.swift').read_text() != expected_manifest: errors.append('dependency graph changed')
    expected_lock = json.loads(git('show', BASE + ':Package.resolved').replace(previous_core, CORE))
    actual_lock = json.loads((root/'Package.resolved').read_text())
    expected_lock.pop('originHash', None)
    actual_lock.pop('originHash', None)
    if actual_lock != expected_lock: errors.append('resolved owner differs')
    for path in GEOMETRIES:
        prior = git('show', BASE + ':' + path)
        current = (root/path).read_text()
        if not current.startswith(prior): errors.append('prior geometry rewritten: ' + path)
        else: errors += geometry_errors(current[len(prior):], 'Frame' in path)
    for path in SWIFT:
        if hashlib.sha256((root/path).read_bytes()).hexdigest() != record.get('sourceSHA256', {}).get(path):
            errors.append('reviewed source digest differs: ' + path)
    errors += source_errors((root/SOURCE).read_text())
    if replay:
        with tempfile.TemporaryDirectory(prefix='medical-angle-predecessor-', dir='/tmp') as directory:
            clone = Path(directory)/'source'
            if command(root, 'git', 'clone', '--quiet', '--no-local', '--no-checkout', str(root), str(clone)).returncode:
                return errors + ['predecessor clone failed']
            if command(clone, 'git', 'checkout', '--quiet', '--detach', BASE).returncode:
                return errors + ['predecessor checkout failed']
            for args in [[sys.executable, 'Scripts/check_consolidation_full_depth.py', 'conformance'],
                         [sys.executable, '-m', 'unittest', 'discover', '-s', 'Scripts/Tests',
                          '-p', 'test_check_consolidation_full_depth.py']]:
                if command(clone, *args).returncode: errors.append('exact predecessor verification failed')
    return errors


if __name__ == '__main__':
    if sys.argv[1:] not in (['lint'], ['conformance']): raise SystemExit(2)
    try: errors = evaluate(ROOT, sys.argv[1] == 'conformance')
    except (OSError, ValueError, KeyError) as error:
        print(json.dumps({'status': 'failed', 'reason': str(error)})); raise SystemExit(2)
    print(json.dumps({'gate': 'medical-angle', 'status': 'fail' if errors else 'pass', 'errors': errors}))
    raise SystemExit(bool(errors))
