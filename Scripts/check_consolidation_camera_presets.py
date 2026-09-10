#!/usr/bin/env python3
# SPDX-License-Identifier: MIT
"""Additive source-bound navigation Medical planning with predecessor replay."""
import hashlib
import json
import re
import sys
import tempfile
from pathlib import Path
sys.dont_write_bytecode = True
from check_consolidation_coordinates import command
ROOT = Path(__file__).resolve().parents[1]
BASE = 'c450d005ad88794b6052d01a0735f86ac6e74674'
CORE = 'bcddd171e0f0fc30185aec7e48e07979ba032980'
SOURCE = 'Sources/VoxeliaMedical/MedicalVolumeCamera.swift'
TEST = 'Tests/VoxeliaMedicalTests/MedicalVolumeCameraTests.swift'
RECORD = 'Governance/CONSOLIDATION_CAMERA_PRESETS.json'
ALLOWED = {SOURCE, TEST, RECORD, 'AGENTS.md', 'Governance/REUSE_LEDGER.json',
           'Scripts/conformance.sh', 'Scripts/check_consolidation_camera_presets.py',
           'Scripts/Tests/test_check_consolidation_camera_presets.py'}


def inventory_errors(paths):
    return [] if set(paths) <= ALLOWED else ['change outside additive navigation scope']


def source_errors(source):
    code = re.sub(r'\s+', '', re.sub(r'(?m)//[^\n]*', '', source))
    tokens = ['MedicalVolumeCameraPreset', 'MedicalVolumeCameraOrientation',
        'MedicalPlanePrescription.radiologicalFrame(reference,',
        'rowDirection=frame.yAxis', 'columnDirection.vector.cross(rowDirection.vector).dot(viewDirection.vector)>0',
        'throwMedicalVolumeCameraRefusal.unsupportedCoordinateHandedness',
        'encoder.append(preset.rawValue)', 'encoder.append(convention.identifier.rawValue)',
        'convention.positiveX,convention.positiveY,convention.positiveZ']
    forbidden = ['DICOM', 'OneRender', 'Metal', 'Task', 'UnsafePointer', 'ParallelVolumeCameraFraming', '0.05']
    return [] if all(x in code for x in tokens) and not any(x in code for x in forbidden) else [
        'anatomical orientation, convention identity or explicit refusal differs']


def record_errors(record):
    valid = record.get('baseCommit') == BASE and record.get('coreRevision') == CORE
    valid = valid and set(record.get('sourceSHA256', {})) == {SOURCE, TEST}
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
        'check_consolidation_volume_framing_alignment', 'check_consolidation_camera_presets')
    if (root/'Scripts/conformance.sh').read_text() != expected: errors.append('gate routing differs')
    record = json.loads((root/RECORD).read_text())
    errors += record_errors(record)
    for path in [SOURCE, TEST]:
        if hashlib.sha256((root/path).read_bytes()).hexdigest() != record.get('sourceSHA256', {}).get(path):
            errors.append('reviewed source digest differs: ' + path)
    errors += source_errors((root/SOURCE).read_text())
    if replay:
        with tempfile.TemporaryDirectory(prefix='medical-camera-presets-predecessor-', dir='/tmp') as directory:
            clone = Path(directory)/'source'
            if command(root, 'git', 'clone', '--quiet', '--no-local', '--no-checkout', str(root), str(clone)).returncode:
                return errors + ['predecessor clone failed']
            if command(clone, 'git', 'checkout', '--quiet', '--detach', BASE).returncode:
                return errors + ['predecessor checkout failed']
            for args in [[sys.executable, 'Scripts/check_consolidation_volume_framing_alignment.py', 'conformance'],
                         [sys.executable, '-m', 'unittest', 'discover', '-s', 'Scripts/Tests',
                          '-p', 'test_check_consolidation_volume_framing_alignment.py']]:
                if command(clone, *args).returncode: errors.append('exact predecessor verification failed')
    return errors


if __name__ == '__main__':
    if sys.argv[1:] not in (['lint'], ['conformance']): raise SystemExit(2)
    try: errors = evaluate(ROOT, sys.argv[1] == 'conformance')
    except (OSError, ValueError, KeyError) as error:
        print(json.dumps({'status': 'failed', 'reason': str(error)})); raise SystemExit(2)
    print(json.dumps({'gate': 'medical-camera-presets', 'status': 'fail' if errors else 'pass', 'errors': errors}))
    raise SystemExit(bool(errors))
