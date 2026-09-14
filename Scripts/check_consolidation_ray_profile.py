#!/usr/bin/env python3
# SPDX-License-Identifier: MIT
"""Medical source-bound ray profiles over verified Core sampling; immutable predecessor replay."""
import hashlib
import json
import re
import sys
import tempfile
from pathlib import Path

sys.dont_write_bytecode = True
from check_consolidation_coordinates import command

ROOT = Path(__file__).resolve().parents[1]
BASE = 'e4f0545f38e7b50fc91d98d5bf75b1e35c93e0f6'
PREVIOUS_CORE = 'cd5b73296d84683c7311e6e5e3f6f3773adecdc6'
CORE = 'e9170901527a700464769102edfbd5e9b671217b'
SOURCE = 'Sources/VoxeliaMedical/MedicalRayProfile.swift'
SUMMARY = 'Sources/VoxeliaMedical/MedicalImageGeometry.swift'
TEST = 'Tests/VoxeliaMedicalTests/MedicalRayProfileTests.swift'
RECORD = 'Governance/CONSOLIDATION_RAY_PROFILE.json'
ALLOWED = {SOURCE, SUMMARY, TEST, RECORD, 'AGENTS.md', 'Governance/REUSE_LEDGER.json',
           'Package.swift', 'Package.resolved', 'Scripts/conformance.sh',
           'Scripts/check_consolidation_ray_profile.py',
           'Scripts/Tests/test_check_consolidation_ray_profile.py'}


def inventory_errors(paths):
    return [] if set(paths) <= ALLOWED else ['change outside Medical statistics scope']


def manifest_errors(before, after):
    return [] if before.count(PREVIOUS_CORE) == 1 and after == before.replace(PREVIOUS_CORE, CORE) else [
        'manifest differs beyond exact verified Core pin']


def lock_errors(before, after):
    expected = json.loads(json.dumps(before))
    matches = [pin for pin in expected['pins'] if pin['identity'] == 'voxeliacore']
    if len(matches) != 1 or matches[0]['state'] != {'revision': PREVIOUS_CORE}:
        return ['predecessor Core lock differs']
    matches[0]['state'] = {'revision': CORE}
    expected['originHash'] = after.get('originHash')
    return [] if expected == after and re.fullmatch('[0-9a-f]{64}', after.get('originHash', '')) else [
        'resolved graph differs beyond exact Core pin and manifest hash']


def source_errors(source, summary):
    # Runtime tests establish the numeric and source semantics; these guards
    # enforce the layer boundary and prohibit local scalar execution.
    code = re.sub(r'/\*.*?\*/|//[^\n]*', '', source + summary, flags=re.S)
    imports = set(re.findall(r'^import (\w+)', code, flags=re.M))
    errors = [] if imports <= {'VoxeliaCore', 'VoxeliaImaging', 'VoxeliaSpatial'} else ['unexpected production import']
    compact = re.sub(r'\s+', '', code)
    if any(token in compact for token in ['.sampleVoxel(', '.sample(atWorldPoint:', '.byte(at:',
        '.calibratedValue(', 'UnsafePointer', 'try!', 'fatalError(']):
        errors.append('Medical contains local sampling or unsafe execution')
    for text in [source, summary]:
        if not text.startswith('// SPDX-License-Identifier: MIT') or '#if !arch(arm64)' not in text:
            errors.append('source license or platform guard missing')
    return errors


def record_errors(record):
    valid = record.get('baseCommit') == BASE and record.get('coreRevision') == CORE
    valid = valid and set(record.get('sourceSHA256', {})) == {SOURCE, SUMMARY, TEST}
    valid = valid and all(record.get(key) is True for key in ['originalSourceRequired', 'reusesReformatPlan', 'explicitValueDomain', 'coreSamplingOnly', 'sourceBoundExtremum', 'meanNavigationRefused', 'descriptiveStatisticsSeparate', 'budgetPreflight', 'cancellationBeforePublication'])
    valid = valid and all(record.get(key) is False for key in ['copiedLegacyCode', 'rendererAdded', 'samplerAdded', 'sourceParsingAdded', 'acceptanceClaim', 'releaseClaim', 'productAdopted', 'clinicalQualification'])
    return [] if valid else ['ray-profile scope or qualification claim differs']


def evaluate(root, replay=False):
    def git(*args):
        result = command(root, 'git', *args)
        if result.returncode: raise ValueError('git evidence unavailable')
        return result.stdout
    errors = inventory_errors(git('diff', '--name-only', BASE, '--').splitlines()
                              + git('ls-files', '--others', '--exclude-standard').splitlines())
    if command(root, 'git', 'merge-base', '--is-ancestor', BASE, 'HEAD').returncode:
        errors.append('predecessor unavailable')
    if any(not (root/path).is_file() for path in ALLOWED): return errors + ['required candidate file missing']
    before = lambda path: git('show', BASE + ':' + path)
    if not (root/'AGENTS.md').read_text().startswith(before('AGENTS.md')):
        errors.append('prior authority rewritten')
    errors += manifest_errors(before('Package.swift'), (root/'Package.swift').read_text())
    errors += lock_errors(json.loads(before('Package.resolved')), json.loads((root/'Package.resolved').read_text()))
    prior = json.loads(before('Governance/REUSE_LEDGER.json'))
    ledger = json.loads((root/'Governance/REUSE_LEDGER.json').read_text())
    entries = ledger.get('entries', [])
    if len(entries) != len(prior['entries']) + 1 or dict(ledger, entries=entries[:-1]) != prior:
        errors.append('historical reuse ledger rewritten')
    elif entries[-1].get('copiedCode') is not False: errors.append('legacy code copied')
    expected = before('Scripts/conformance.sh').replace(
        'check_consolidation_world_nearest_boundary_alignment', 'check_consolidation_ray_profile')
    if (root/'Scripts/conformance.sh').read_text() != expected: errors.append('gate routing differs')
    record = json.loads((root/RECORD).read_text())
    errors += record_errors(record)
    for path in [SOURCE, SUMMARY, TEST]:
        if hashlib.sha256((root/path).read_bytes()).hexdigest() != record.get('sourceSHA256', {}).get(path):
            errors.append('reviewed source digest differs: ' + path)
    errors += source_errors((root/SOURCE).read_text(), (root/SUMMARY).read_text())
    if not (root/SUMMARY).read_text().startswith(before(SUMMARY)):
        errors.append('existing image geometry rewritten')
    if replay:
        with tempfile.TemporaryDirectory(prefix='medical-ray-profile-predecessor-', dir='/tmp') as directory:
            clone = Path(directory)/'source'
            if command(root, 'git', 'clone', '--quiet', '--no-local', '--no-checkout', str(root), str(clone)).returncode:
                return errors + ['predecessor clone failed']
            if command(clone, 'git', 'checkout', '--quiet', '--detach', BASE).returncode:
                return errors + ['predecessor checkout failed']
            for args in [[sys.executable, 'Scripts/check_consolidation_world_nearest_boundary_alignment.py', 'conformance'],
                         [sys.executable, '-m', 'unittest', 'discover', '-s', 'Scripts/Tests',
                          '-p', 'test_check_consolidation_world_nearest_boundary_alignment.py']]:
                if command(clone, *args).returncode: errors.append('exact predecessor verification failed')
    return errors


if __name__ == '__main__':
    if sys.argv[1:] not in (['lint'], ['conformance']): raise SystemExit(2)
    try: errors = evaluate(ROOT, sys.argv[1] == 'conformance')
    except (OSError, ValueError, KeyError) as error:
        print(json.dumps({'status': 'failed', 'reason': str(error)})); raise SystemExit(2)
    print(json.dumps({'gate': 'medical-ray-profile', 'status': 'fail' if errors else 'pass', 'errors': errors}))
    raise SystemExit(bool(errors))
