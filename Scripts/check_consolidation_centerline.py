#!/usr/bin/env python3
# SPDX-License-Identifier: MIT
"""Source-bound centerlines and cross-sections over verified generic Core path geometry."""
import hashlib
import json
import re
import sys
import tempfile
from pathlib import Path

sys.dont_write_bytecode = True
from check_consolidation_coordinates import command

ROOT = Path(__file__).resolve().parents[1]
BASE = '15ffb00bc59fcb9abc668725bc95e3507125d5bb'
PREVIOUS_CORE = '74c800a78e4e480fd2ca12c3cb88df75e1553917'
CORE = '04515193f34b9545e7bc395b2cdaca09bbfa5969'
SOURCE = 'Sources/VoxeliaMedical/MedicalCenterline.swift'
TEST = 'Tests/VoxeliaMedicalTests/MedicalCenterlineTests.swift'
RECORD = 'Governance/CONSOLIDATION_CENTERLINE.json'
SOURCES = {'Sources/VoxeliaMedical/MedicalImageGeometry.swift', 'Sources/VoxeliaMedical/MedicalCenterlineSection.swift', 'Sources/VoxeliaMedical/MedicalCenterline.swift'}
BOUND = SOURCES | {TEST}
ALLOWED = {SOURCE, TEST, RECORD, 'AGENTS.md', 'Governance/REUSE_LEDGER.json',
           'Package.swift', 'Package.resolved', 'Scripts/conformance.sh',
           'Scripts/check_consolidation_centerline.py',
           'Scripts/Tests/test_check_consolidation_centerline.py'} | SOURCES


def inventory_errors(paths):
    return [] if set(paths) <= ALLOWED else ['change outside Medical centerline scope']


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


def source_errors(source):
    # Runtime tests establish the numeric and source semantics; these guards
    # enforce the layer boundary and prohibit local scalar execution.
    code = re.sub(r'/\*.*?\*/|//[^\n]*', '', source, flags=re.S)
    imports = set(re.findall(r'^import (\w+)', code, flags=re.M))
    errors = [] if imports <= {'VoxeliaCore', 'VoxeliaImaging', 'VoxeliaSpatial'} else ['unexpected production import']
    compact = re.sub(r'\s+', '', code)
    if any(token in compact for token in ['.sampleVoxel(', '.sample(atWorldPoint:', '.byte(at:',
        '.calibratedValue(', 'UnsafePointer', 'try!', 'fatalError(']):
        errors.append('Medical contains local sampling or unsafe execution')
    for text in [source]:
        if not text.startswith('// SPDX-License-Identifier: MIT') or '#if !arch(arm64)' not in text:
            errors.append('source license or platform guard missing')
    return errors


def record_errors(record):
    valid = record.get('baseCommit') == BASE and record.get('coreRevision') == CORE
    valid = valid and set(record.get('sourceSHA256', {})) == BOUND
    valid = valid and all(record.get(key) is True for key in ['originalSourceLocationsRequired', 'corePathGeometry', 'explicitStationAndSectionLimits', 'fullSpatialBinding', 'capturesRequestedValuePipeline', 'reusesReformatPlan', 'sourceGeometryOnlyBridge', 'missingValuesPreserved', 'unknownUnitsPreserved'])
    valid = valid and all(record.get(key) is False for key in ['copiedLegacyCode', 'rendererAdded', 'samplerAdded', 'sourceParsingAdded', 'silentCoarsening', 'productAdopted', 'acceptanceClaim', 'releaseClaim', 'clinicalQualification'])
    return [] if valid else ['centerline scope or qualification claim differs']


BRIDGE = '\nextension MedicalImageGeometry {\n  /// Internal path ingress reuses the complete original-location validation.\n  func validateCenterlineLocation(_ location: MedicalImageLocation) throws {\n    try validate(location)\n  }\n\n  /// Internal station admission after Core interpolates an admitted source path.\n  /// No intensity or tissue membership is implied by geometric containment.\n  func centerlineStationLocation(at position: FinitePoint3D) throws -> MedicalImageLocation {\n    let location = MedicalImageLocation(position: position, geometry: self)\n    try validate(location)\n    return location\n  }\n}\n'

def bridge_errors(before, after):
    return [] if after == before + BRIDGE else ['source geometry changed beyond the two validation bridges']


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
        'check_consolidation_oriented_projection', 'check_consolidation_centerline')
    if (root/'Scripts/conformance.sh').read_text() != expected: errors.append('gate routing differs')
    record = json.loads((root/RECORD).read_text())
    errors += record_errors(record)
    for path in BOUND:
        if hashlib.sha256((root/path).read_bytes()).hexdigest() != record.get('sourceSHA256', {}).get(path):
            errors.append('reviewed source digest differs: ' + path)
    for source in SOURCES:
        errors += source_errors((root/source).read_text())
    geometry = 'Sources/VoxeliaMedical/MedicalImageGeometry.swift'
    errors += bridge_errors(before(geometry), (root/geometry).read_text())
    if replay:
        with tempfile.TemporaryDirectory(prefix='medical-centerline-predecessor-', dir='/tmp') as directory:
            clone = Path(directory)/'source'
            if command(root, 'git', 'clone', '--quiet', '--no-local', '--no-checkout', str(root), str(clone)).returncode:
                return errors + ['predecessor clone failed']
            if command(clone, 'git', 'checkout', '--quiet', '--detach', BASE).returncode:
                return errors + ['predecessor checkout failed']
            for args in [[sys.executable, 'Scripts/check_consolidation_oriented_projection.py', 'conformance'],
                         [sys.executable, '-m', 'unittest', 'discover', '-s', 'Scripts/Tests',
                          '-p', 'test_check_consolidation_oriented_projection.py']]:
                if command(clone, *args).returncode: errors.append('exact predecessor verification failed')
    return errors


if __name__ == '__main__':
    if sys.argv[1:] not in (['lint'], ['conformance']): raise SystemExit(2)
    try: errors = evaluate(ROOT, sys.argv[1] == 'conformance')
    except (OSError, ValueError, KeyError) as error:
        print(json.dumps({'status': 'failed', 'reason': str(error)})); raise SystemExit(2)
    print(json.dumps({'gate': 'medical-centerline', 'status': 'fail' if errors else 'pass', 'errors': errors}))
    raise SystemExit(bool(errors))
