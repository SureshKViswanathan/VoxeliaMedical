#!/usr/bin/env python3
# SPDX-License-Identifier: MIT
"""Additive source-bound frame probe plans; execution remains in Core."""
import hashlib
import json
from pathlib import Path
import re
import sys
import tempfile
sys.dont_write_bytecode = True
from check_consolidation_coordinates import command
ROOT = Path(__file__).resolve().parents[1]
BASE = 'f7541da6b653125e5f5f2f522f7bac9a286de27b'
CORE = '7fe568f4af7204418189854ffb33c0622768ddaf'
RECORD = 'Governance/CONSOLIDATION_FRAME_PROBE.json'
SWIFT = {'Sources/VoxeliaMedical/MedicalImageFrameProbe.swift', 'Tests/VoxeliaMedicalTests/MedicalImageFrameProbeTests.swift'}
ALLOWED = SWIFT | {'AGENTS.md', RECORD, 'Governance/REUSE_LEDGER.json', 'Scripts/conformance.sh',
                  'Scripts/check_consolidation_frame_probe.py', 'Scripts/Tests/test_check_consolidation_frame_probe.py'}


def inventory_errors(paths):
    return [] if set(paths) <= ALLOWED else ['change outside additive frame probe scope']


def record_errors(record):
    valid = record.get('baseCommit') == BASE and record.get('coreRevision') == CORE
    valid = valid and record.get('frameProbePlansAdded') is True and set(record.get('sourceSHA256', {})) == SWIFT
    valid = valid and all(record.get(k) is False for k in ['sourceCopiedFromLegacy', 'inputProfileExpanded',
        'rendererAdded', 'samplingImplemented', 'acceptanceClaim', 'releaseClaim', 'liveProductAdoptionClaim'])
    return [] if valid else ['frame probe scope or qualification differs']


def source_errors(source):
    code = re.sub(r'(?m)//[^\n]*', '', source)
    errors = []
    if set(re.findall(r'(?m)^\s*import\s+(\w+)', code)) != {'VoxeliaCore', 'VoxeliaImaging', 'VoxeliaSpatial'}:
        errors.append('Medical frame probe dependency boundary differs')
    for token in ['DICOM', 'Metal', 'CGImage', 'Task', 'Unsafe', 'storedInteger(', 'ScalarGridSampling.execute', 'try!']:
        if token in code: errors.append('execution or source interpretation added: ' + token)
    for token in ['source.geometry.location(at: location.pixel) == location', 'source.frame.plane.field.requireSourceVolume()',
                  'ScalarPlaneProjection(grid: reference).worldPosition(at: location.pixel)',
                  'columns: 1, rows: 1', 'firstOffset: 0, lastOffset: 0, sampleCount: 1',
                  'interpolation: .nearest, values: .stored', 'interpolation: .nearest, values: .pipeline(source.valuePipeline)',
                  'stored.requestIdentity == storedRequest.contentIdentity',
                  'calibrated.requestIdentity == calibratedRequest.contentIdentity',
                  'stored.samples.count == 1, calibrated.samples.count == 1',
                  'MedicalScalarValueIdentityLibrary.computedTomographyHounsfieldDomain',
                  'MedicalScalarValueIdentityLibrary.hounsfieldUnit']:
        if token not in code: errors.append('frame probe invariant missing: ' + token)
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
    for name in ['Package.swift', 'Package.resolved']:
        if (root/name).read_text() != git('show', BASE + ':' + name): errors.append('dependency changed: ' + name)
    if not (root/'AGENTS.md').read_text().startswith(git('show', BASE + ':AGENTS.md')): errors.append('historical authority rewritten')
    old = json.loads(git('show', BASE + ':Governance/REUSE_LEDGER.json'))
    ledger = json.loads((root/'Governance/REUSE_LEDGER.json').read_text())
    if ledger.get('entries', [])[:-1] != old['entries'] or ledger.get('entries', [{}])[-1].get('copiedCode') is not False:
        errors.append('conceptual reuse ledger differs')
    expected = git('show', BASE + ':Scripts/conformance.sh').replace('check_consolidation_presentation_retry_alignment.py', 'check_consolidation_frame_probe.py')
    if (root/'Scripts/conformance.sh').read_text() != expected: errors.append('verification routing differs')
    record = json.loads((root/RECORD).read_text()); errors += record_errors(record)
    for path in SWIFT:
        if hashlib.sha256((root/path).read_bytes()).hexdigest() != record.get('sourceSHA256', {}).get(path):
            errors.append('reviewed probe source digest differs: ' + path)
    errors += source_errors((root/'Sources/VoxeliaMedical/MedicalImageFrameProbe.swift').read_text())
    if replay:
        with tempfile.TemporaryDirectory(prefix='medical-frame-probe-predecessor-', dir='/tmp') as directory:
            clone = Path(directory)/'source'
            if command(root, 'git', 'clone', '--quiet', '--no-local', '--no-checkout', str(root), str(clone)).returncode:
                return errors + ['predecessor clone failed']
            if command(clone, 'git', 'checkout', '--quiet', '--detach', BASE).returncode: return errors + ['predecessor checkout failed']
            for args in [[sys.executable, 'Scripts/check_consolidation_presentation_retry_alignment.py', 'conformance'],
                         [sys.executable, '-m', 'unittest', 'discover', '-s', 'Scripts/Tests',
                          '-p', 'test_check_consolidation_presentation_retry_alignment.py']]:
                if command(clone, *args).returncode: errors.append('exact predecessor verification failed')
    return errors


if __name__ == '__main__':
    if sys.argv[1:] not in (['lint'], ['conformance']): raise SystemExit(2)
    try: errors = evaluate(ROOT, replay=sys.argv[1] == 'conformance')
    except (OSError, ValueError, KeyError) as error:
        print(json.dumps({'status': 'failed', 'reason': str(error)})); raise SystemExit(2)
    print(json.dumps({'gate': 'medical-frame-probe', 'status': 'fail' if errors else 'pass', 'errors': errors}))
    raise SystemExit(bool(errors))
