#!/usr/bin/env python3
# SPDX-License-Identifier: MIT
"""Fresh Medical sequence binding and exact verified Core timeline adoption."""
import hashlib
import json
import re
import sys
import tempfile
from pathlib import Path

sys.dont_write_bytecode = True
from check_consolidation_coordinates import command

ROOT = Path(__file__).resolve().parents[1]
BASE = '2ff33507a47393642fc1cc7cb865394f4adeba4a'
PREVIOUS_CORE = 'a13a8acdc181f19e6759518dd0e97cf949cf2728'
CORE = '42e3f2316f07a7f21def5f024cf25deb6da14f03'
SOURCE = 'Sources/VoxeliaMedical/MedicalFrameSequence.swift'
TEST = 'Tests/VoxeliaMedicalTests/MedicalFrameSequenceTests.swift'
RECORD = 'Governance/CONSOLIDATION_FRAME_TIMING.json'
BOUND = {SOURCE, TEST}
ALLOWED = BOUND | {RECORD, 'AGENTS.md', 'Governance/REUSE_LEDGER.json', 'Package.swift',
    'Package.resolved', 'Scripts/conformance.sh', 'Scripts/check_consolidation_frame_timing.py',
    'Scripts/Tests/test_check_consolidation_frame_timing.py'}
TRUE_CLAIMS = ['freshSourceBinding', 'frameGeometryAndValuesPreserved', 'explicitFrameLimit',
    'explicitReviewTiming', 'sharedCoreTimeline', 'cancellationBeforePublication']
FALSE_CLAIMS = ['copiedLegacyCode', 'rendererAdded', 'sourceParsingAdded', 'persistenceAdded',
    'productAdopted', 'acceptanceClaim', 'releaseClaim', 'clinicalQualification']
REQUIRED = ['try Task.checkCancellation()', 'guard maximumFrameCount > 0',
    'frames.count <= maximumFrameCount', 'declaredFrameCount.map({ $0 <= maximumFrameCount }) ?? true',
    'frame.originalIndex != position', 'identities.insert(frame.source.frame.identity)',
    'encoder.append(originalIdentity.digest)', 'encoder.append(frame.source.frame.contentIdentity)',
    'encoder.append(frame.source.valuePipeline.contentIdentity)', 'encoder.append(frame.source.geometry.contentIdentity)',
    'try encoder.append(frame.source.displayPixelAspectRatio)', 'guard sequence.structuralIssues.isEmpty',
    'guard durations.count == sequence.frames.count', 'ScalarFrameTimeline(durations: durations, mode: mode, budget: budget)',
    'diagnosticTimingEligible = reviewReason == nil && structuralIssues.isEmpty',
    'guard sequence.contentIdentity == sequenceIdentity', 'encoder.append(interpretationIdentity.digest)']


def inventory_errors(paths):
    return [] if set(paths) <= ALLOWED else ['change outside Medical frame timing scope']


def source_errors(source):
    code = re.sub(r'/\*.*?\*/|//[^\n]*', '', source, flags=re.S)
    imports = set(re.findall(r'^import (\w+)', code, flags=re.M))
    errors = [] if imports <= {'VoxeliaCore', 'VoxeliaImaging'} else ['unexpected production import']
    compact = re.sub(r'\s+', '', code)
    for token in REQUIRED:
        if re.sub(r'\s+', '', token) not in compact: errors.append('missing timing guard: ' + token)
    for token in ['Codable', 'JSONDecoder', 'FileManager', 'UnsafePointer', 'try!', 'fatalError(',
                  'Task.sleep', 'Date(', 'ContinuousClock', '.sampleVoxel(', 'DICOM', 'OnePixel']:
        if token in compact: errors.append('unexpected owner responsibility: ' + token)
    if not source.startswith('// SPDX-License-Identifier: MIT'): errors.append('source license missing')
    return errors


def record_errors(record):
    valid = record.get('baseCommit') == BASE and record.get('coreRevision') == CORE
    valid = valid and set(record.get('sourceSHA256', {})) == BOUND
    valid = valid and all(record.get(key) is True for key in TRUE_CLAIMS)
    valid = valid and all(record.get(key) is False for key in FALSE_CLAIMS)
    return [] if valid else ['timing scope or qualification claim differs']


def manifest_errors(before, after):
    return [] if before.count(PREVIOUS_CORE) == 1 and after == before.replace(PREVIOUS_CORE, CORE) else ['owner manifest differs']


def lock_errors(before, after):
    before = json.loads(json.dumps(before)); after = json.loads(json.dumps(after))
    before.pop('originHash', None); after.pop('originHash', None)
    pins = [pin for pin in before['pins'] if pin['identity'] == 'voxeliacore']
    if len(pins) != 1 or pins[0]['state'] != {'revision': PREVIOUS_CORE}: return ['previous Core lock differs']
    pins[0]['state'] = {'revision': CORE}
    return [] if before == after else ['owner lock graph differs']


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
    if not (root/'AGENTS.md').read_text().startswith(before('AGENTS.md')): errors.append('prior authority rewritten')
    errors += manifest_errors(before('Package.swift'), (root/'Package.swift').read_text())
    errors += lock_errors(json.loads(before('Package.resolved')), json.loads((root/'Package.resolved').read_text()))
    prior = json.loads(before('Governance/REUSE_LEDGER.json'))
    ledger = json.loads((root/'Governance/REUSE_LEDGER.json').read_text())
    entries = ledger.get('entries', [])
    if len(entries) != len(prior['entries']) + 1 or dict(ledger, entries=entries[:-1]) != prior:
        errors.append('historical reuse ledger rewritten')
    elif entries[-1].get('copiedCode') is not False: errors.append('legacy code copied')
    expected = before('Scripts/conformance.sh').replace('check_consolidation_resident_preflight_alignment', 'check_consolidation_frame_timing')
    if (root/'Scripts/conformance.sh').read_text() != expected: errors.append('gate routing differs')
    record = json.loads((root/RECORD).read_text())
    errors += record_errors(record)
    for path in BOUND:
        if hashlib.sha256((root/path).read_bytes()).hexdigest() != record.get('sourceSHA256', {}).get(path):
            errors.append('reviewed source digest differs: ' + path)
    errors += source_errors((root/SOURCE).read_text())
    if replay:
        with tempfile.TemporaryDirectory(prefix='medical-frame-timing-predecessor-', dir='/tmp') as directory:
            clone = Path(directory)/'source'
            if command(root, 'git', 'clone', '--quiet', '--no-local', '--no-checkout', str(root), str(clone)).returncode:
                return errors + ['predecessor clone failed']
            if command(clone, 'git', 'checkout', '--quiet', '--detach', BASE).returncode:
                return errors + ['predecessor checkout failed']
            for args in [[sys.executable, 'Scripts/check_consolidation_resident_preflight_alignment.py', 'conformance'],
                         [sys.executable, '-m', 'unittest', 'discover', '-s', 'Scripts/Tests',
                          '-p', 'test_check_consolidation_resident_preflight_alignment.py']]:
                if command(clone, *args).returncode: errors.append('exact predecessor verification failed')
    return errors


if __name__ == '__main__':
    if sys.argv[1:] not in (['lint'], ['conformance']): raise SystemExit(2)
    try: errors = evaluate(ROOT, sys.argv[1] == 'conformance')
    except (OSError, ValueError, KeyError) as error:
        print(json.dumps({'status': 'failed', 'reason': str(error)})); raise SystemExit(2)
    print(json.dumps({'gate': 'medical-frame-timing', 'status': 'fail' if errors else 'pass', 'errors': errors}))
    raise SystemExit(bool(errors))
