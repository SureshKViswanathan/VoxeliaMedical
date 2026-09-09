#!/usr/bin/env python3
# SPDX-License-Identifier: MIT
"""Source-bound individual images with optional geometric evidence and shared presentation rules."""
import hashlib
import json
import os
from pathlib import Path
import re
import subprocess
import sys
import tempfile
sys.dont_write_bytecode = True
os.environ['PYTHONDONTWRITEBYTECODE'] = '1'
from check_consolidation_coordinates import command
ROOT = Path(__file__).resolve().parents[1]
BASE = '9953e4a41d211214de9771e21af15f2af040bc69'
PREVIOUS_CORE = '82b4b56a0f928f60c7cbb082e2714d626ae7bb8e'
CORE = '0d8c72c11902eeb1f96f60459754b62d32095e3d'
RECORD = 'Governance/CONSOLIDATION_IMAGE_FRAMES.json'
SWIFT = {'Sources/VoxeliaMedical/MedicalImageFrame.swift', 'Sources/VoxeliaMedical/MedicalImageFrameGeometry.swift',
         'Sources/VoxeliaMedical/MedicalPlanePresentation.swift', 'Tests/VoxeliaMedicalTests/MedicalImageFrameTests.swift'}
ALLOWED = SWIFT | {'AGENTS.md', 'Package.swift', 'Package.resolved', RECORD, 'Governance/REUSE_LEDGER.json',
    'Scripts/conformance.sh', 'Scripts/check_consolidation_image_frames.py', 'Scripts/Tests/test_check_consolidation_image_frames.py'}

def inventory_errors(paths):
    return [] if set(paths) <= ALLOWED else ['change outside Medical image-frame scope']

def record_errors(record):
    valid = record.get('baseCommit') == BASE and record.get('coreRevision') == CORE and record.get('imageFrameContractsAdded') is True
    valid = valid and set(record.get('sourceSHA256', {})) == SWIFT
    valid = valid and all(record.get(key) is False for key in ['sourceCopiedFromLegacy', 'inputProfileExpanded',
        'rendererAdded', 'activeSelectionMade', 'acceptanceClaim', 'releaseClaim', 'liveProductAdoptionClaim'])
    return [] if valid else ['Medical image-frame scope or qualification differs']

def source_errors(source):
    code = re.sub(r'(?m)//[^\n]*', '', source)
    errors = []
    if set(re.findall(r'(?m)^\s*import\s+(\w+)', code)) != {'VoxeliaCore', 'VoxeliaImaging', 'VoxeliaSpatial'}:
        errors.append('Medical image-frame dependency boundary differs')
    for token in ['DICOM', 'Metal', 'CGImage', 'Task', 'Unsafe', 'storedInteger(', 'ScalarGridSampling.execute', 'try!']:
        if token in code: errors.append('execution or source interpretation added to Medical: ' + token)
    for token in ['frame.plane.field.requireSourceVolume()', 'frame.plane.samplingGrid()',
                  'source.frame.contentIdentity == viewport.sourceFrameIdentity',
                  'displayPixelAspectRatio: source.displayPixelAspectRatio',
                  'firstOffset: 0, lastOffset: 0, sampleCount: 1', 'values: .pipeline(source.valuePipeline)']:
        if token not in code: errors.append('source-frame plan invariant missing: ' + token)
    return errors

def manifest_errors(before, after):
    return [] if before.count(PREVIOUS_CORE) == 1 and after == before.replace(PREVIOUS_CORE, CORE) else ['manifest differs beyond exact Core revision']

def evaluate(root, replay=False):
    def git(*args):
        result = command(root, 'git', *args)
        if result.returncode: raise ValueError('Git input unavailable')
        return result.stdout
    git('merge-base', '--is-ancestor', BASE, 'HEAD')
    paths = git('diff', '--name-only', BASE, '--').splitlines() + git('ls-files', '--others', '--exclude-standard').splitlines()
    errors = inventory_errors(paths)
    if any(not (root / p).is_file() for p in ALLOWED): errors.append('required successor file missing')
    errors += manifest_errors(git('show', BASE + ':Package.swift'), (root / 'Package.swift').read_text())
    before_lock = json.loads(git('show', BASE + ':Package.resolved'))
    expected = before_lock['pins']
    matches = [p for p in expected if p['identity'] == 'voxeliacore']
    if len(matches) != 1 or matches[0]['state'] != {'revision': PREVIOUS_CORE}: errors.append('predecessor Core lock differs')
    else: matches[0]['state'] = {'revision': CORE}
    after_lock = json.loads((root / 'Package.resolved').read_text())
    if after_lock.get('pins') != expected or after_lock.get('version') != before_lock['version'] or set(after_lock) != set(before_lock):
        errors.append('dependency lock differs beyond exact Core revision')
    if not (root / 'AGENTS.md').read_text().startswith(git('show', BASE + ':AGENTS.md')): errors.append('historical authority rewritten')
    old_ledger = json.loads(git('show', BASE + ':Governance/REUSE_LEDGER.json'))
    ledger = json.loads((root / 'Governance/REUSE_LEDGER.json').read_text())
    if ledger.get('entries', [])[:-1] != old_ledger['entries'] or ledger.get('entries', [{}])[-1].get('copiedCode') is not False:
        errors.append('conceptual reuse ledger differs')
    expected_script = git('show', BASE + ':Scripts/conformance.sh').replace('check_consolidation_coordinates.py', 'check_consolidation_image_frames.py')
    if (root / 'Scripts/conformance.sh').read_text() != expected_script: errors.append('verification routing differs')
    record = json.loads((root / RECORD).read_text()); errors += record_errors(record)
    for path in SWIFT:
        if hashlib.sha256((root / path).read_bytes()).hexdigest() != record.get('sourceSHA256', {}).get(path): errors.append('reviewed frame source digest differs: ' + path)
    errors += source_errors((root / 'Sources/VoxeliaMedical/MedicalImageFrame.swift').read_text())
    presentation = (root / 'Sources/VoxeliaMedical/MedicalPlanePresentation.swift').read_text()
    for token in ['frameIdentity == sourceFrameIdentity', 'values.contentIdentity == valuePipelineIdentity',
                  'request.interpolation == .nearest, integralReduction', 'sourceFrameIdentity: sourceFrameIdentity']:
        if token not in presentation: errors.append('shared presentation binding/applicability missing: ' + token)
    if replay:
        with tempfile.TemporaryDirectory(prefix='medical-image-frame-predecessor-', dir='/tmp') as directory:
            clone = Path(directory) / 'source'
            if command(root, 'git', 'clone', '--quiet', '--no-local', '--no-checkout', str(root), str(clone)).returncode: return errors + ['predecessor clone failed']
            if command(clone, 'git', 'checkout', '--quiet', '--detach', BASE).returncode: return errors + ['predecessor checkout failed']
            for args in [[sys.executable, 'Scripts/check_consolidation_coordinates.py', 'conformance'],
                         [sys.executable, '-m', 'unittest', 'discover', '-s', 'Scripts/Tests', '-p', 'test_check_consolidation_coordinates.py']]:
                if command(clone, *args).returncode: errors.append('exact predecessor verification failed')
    return errors

if __name__ == '__main__':
    if sys.argv[1:] not in (['lint'], ['conformance']): raise SystemExit(2)
    try: errors = evaluate(ROOT, replay=sys.argv[1] == 'conformance')
    except (OSError, ValueError, KeyError, subprocess.SubprocessError) as error:
        print(json.dumps({'status': 'failed', 'reason': str(error)})); raise SystemExit(2)
    print(json.dumps({'gate': 'medical-image-frames', 'status': 'fail' if errors else 'pass', 'errors': errors}))
    raise SystemExit(bool(errors))
