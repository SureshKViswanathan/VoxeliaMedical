#!/usr/bin/env python3
# SPDX-License-Identifier: MIT
"""Additive source-bound full-depth Medical planning with predecessor replay."""
import hashlib
import json
import re
import sys
import tempfile
from pathlib import Path
sys.dont_write_bytecode = True
from check_consolidation_coordinates import command
ROOT = Path(__file__).resolve().parents[1]
BASE = 'd0c4e09fc05287c4436e29174cbd4f63647a4581'
CORE = '5622551f165f93ef8cf4b8f3046064058ee33790'
SOURCE = 'Sources/VoxeliaMedical/MedicalFullDepthProjection.swift'
TEST = 'Tests/VoxeliaMedicalTests/MedicalFullDepthProjectionTests.swift'
RECORD = 'Governance/CONSOLIDATION_FULL_DEPTH.json'
ALLOWED = {SOURCE, TEST, RECORD, 'AGENTS.md', 'Governance/REUSE_LEDGER.json',
           'Scripts/conformance.sh', 'Scripts/check_consolidation_full_depth.py',
           'Scripts/Tests/test_check_consolidation_full_depth.py'}


def inventory_errors(paths):
    return [] if set(paths) <= ALLOWED else ['change outside additive full-depth scope']


def source_errors(source):
    code = re.sub(r'(?m)//[^\n]*', '', source)
    compact = re.sub(r'\s+', '', code)
    errors = []
    if set(re.findall(r'(?m)^import\s+(\w+)', code)) != {'VoxeliaCore', 'VoxeliaImaging', 'VoxeliaSpatial'}:
        errors.append('dependency boundary changed')
    for token in ['guardmode!=.slice', 'depth.lastOffset-depth.firstOffset',
                  'depth.firstOffset+thickness/2', 'MedicalSlabPrescription(',
                  'maximumSampleSpacingMM:maximumSampleSpacingMM,maximumSamples:maximumSamples',
                  'guardsource.field.fieldIdentity==sourceFieldIdentity',
                  'MedicalReformatPlan(source:source,prescription:prescription,slab:slab,',
                  'encoder.append(referenceStackIdentity)', 'encoder.append(UInt64(maximumSamples))']:
        if token not in compact: errors.append('required planning contract missing: ' + token)
    if re.search(r'\b(DICOM|OneRender|Metal|Task|UnsafePointer|execute|storedInteger)\b', code):
        errors.append('source interpretation or execution moved into Medical plan')
    return errors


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
        'check_consolidation_frame_intersection.py', 'check_consolidation_full_depth.py')
    if (root/'Scripts/conformance.sh').read_text() != expected: errors.append('gate routing differs')
    record = json.loads((root/RECORD).read_text())
    errors += record_errors(record)
    for path in [SOURCE, TEST]:
        if hashlib.sha256((root/path).read_bytes()).hexdigest() != record.get('sourceSHA256', {}).get(path):
            errors.append('reviewed source digest differs: ' + path)
    errors += source_errors((root/SOURCE).read_text())
    if replay:
        with tempfile.TemporaryDirectory(prefix='medical-full-depth-predecessor-', dir='/tmp') as directory:
            clone = Path(directory)/'source'
            if command(root, 'git', 'clone', '--quiet', '--no-local', '--no-checkout', str(root), str(clone)).returncode:
                return errors + ['predecessor clone failed']
            if command(clone, 'git', 'checkout', '--quiet', '--detach', BASE).returncode:
                return errors + ['predecessor checkout failed']
            for args in [[sys.executable, 'Scripts/check_consolidation_frame_intersection.py', 'conformance'],
                         [sys.executable, '-m', 'unittest', 'discover', '-s', 'Scripts/Tests',
                          '-p', 'test_check_consolidation_frame_intersection.py']]:
                if command(clone, *args).returncode: errors.append('exact predecessor verification failed')
    return errors


if __name__ == '__main__':
    if sys.argv[1:] not in (['lint'], ['conformance']): raise SystemExit(2)
    try: errors = evaluate(ROOT, sys.argv[1] == 'conformance')
    except (OSError, ValueError, KeyError) as error:
        print(json.dumps({'status': 'failed', 'reason': str(error)})); raise SystemExit(2)
    print(json.dumps({'gate': 'medical-full-depth', 'status': 'fail' if errors else 'pass', 'errors': errors}))
    raise SystemExit(bool(errors))
