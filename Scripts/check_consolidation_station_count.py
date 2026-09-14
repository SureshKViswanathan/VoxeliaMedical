#!/usr/bin/env python3
# SPDX-License-Identifier: MIT
"""Medical exact centerline station count over verified generic Core geometry."""
import hashlib
import json
import re
import sys
import tempfile
from pathlib import Path

sys.dont_write_bytecode = True
from check_consolidation_coordinates import command

ROOT = Path(__file__).resolve().parents[1]
BASE = '108b52d88afca31098f2153b7eb31fc8b768d84c'
CORE = '76330d1f3d77d0b79fe76bc23e0dc90d50dd794a'
OLD_CORE = 'd25f09113a15c911ce4a3c1790d6f54dee0e281a'
SOURCES = {'Sources/VoxeliaMedical/MedicalCenterline.swift'}
TEST = 'Tests/VoxeliaMedicalTests/MedicalCenterlineCountTests.swift'
RECORD = 'Governance/CONSOLIDATION_STATION_COUNT.json'
BOUND = SOURCES | {TEST}
ALLOWED = BOUND | {'Package.swift', 'Package.resolved', RECORD, 'AGENTS.md', 'Governance/REUSE_LEDGER.json', 'Scripts/conformance.sh',
                  'Scripts/check_consolidation_station_count.py',
                  'Scripts/Tests/test_check_consolidation_station_count.py'}
TRUE_CLAIMS = ['sourceAndValueBinding', 'fullSpatialBinding', 'sharedCoreStationAndTransport',
               'historicalGeometryIdentityPreserved', 'explicitCountAdmission']
FALSE_CLAIMS = ['copiedLegacyCode', 'rendererAdded', 'samplerAdded', 'sourceParsingAdded',
                'productAdopted', 'acceptanceClaim', 'releaseClaim', 'clinicalQualification']


def inventory_errors(paths):
    return [] if set(paths) <= ALLOWED else ['change outside Medical exact station count scope']


def source_errors(source):
    code = re.sub(r'/\*.*?\*/|//[^\n]*', '', source, flags=re.S)
    imports = set(re.findall(r'^import (\w+)', code, flags=re.M))
    errors = [] if imports <= {'VoxeliaCore', 'VoxeliaImaging', 'VoxeliaSpatial'} else ['unexpected production import']
    compact = re.sub(r'\s+', '', code)
    if any(token in compact for token in ['.sampleVoxel(', '.sample(atWorldPoint:', '.byte(at:',
        '.calibratedValue(', 'UnsafePointer', 'try!', 'fatalError(']):
        errors.append('Medical contains local sampling or unsafe execution')
    if not source.startswith('// SPDX-License-Identifier: MIT'):
        errors.append('source license missing')
    return errors


def record_errors(record):
    valid = record.get('baseCommit') == BASE and record.get('coreRevision') == CORE
    valid = valid and set(record.get('sourceSHA256', {})) == BOUND
    valid = valid and all(record.get(key) is True for key in TRUE_CLAIMS)
    valid = valid and all(record.get(key) is False for key in FALSE_CLAIMS)
    return [] if valid else ['centerline station count scope or qualification claim differs']


def digest_errors(path, data, expected):
    return [] if hashlib.sha256(data).hexdigest() == expected else ['reviewed source digest differs: ' + path]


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
    for path in ['Package.swift', 'Package.resolved']:
        previous = before(path).replace(OLD_CORE, CORE)
        current = (root/path).read_text()
        if path == 'Package.swift':
            if current != previous: errors.append('exact owner graph changed')
        else:
            previous = json.loads(previous); current = json.loads(current)
            previous.pop('originHash', None); current.pop('originHash', None)
            if current != previous: errors.append('exact lock graph changed')
    prior = json.loads(before('Governance/REUSE_LEDGER.json'))
    ledger = json.loads((root/'Governance/REUSE_LEDGER.json').read_text())
    entries = ledger.get('entries', [])
    if len(entries) != len(prior['entries']) + 1 or dict(ledger, entries=entries[:-1]) != prior:
        errors.append('historical reuse ledger rewritten')
    elif entries[-1].get('copiedCode') is not False: errors.append('legacy code copied')
    expected = before('Scripts/conformance.sh').replace('check_consolidation_cpr_presentation', 'check_consolidation_station_count')
    if (root/'Scripts/conformance.sh').read_text() != expected: errors.append('gate routing differs')
    record = json.loads((root/RECORD).read_text())
    errors += record_errors(record)
    for path in BOUND:
        errors += digest_errors(path, (root/path).read_bytes(), record.get('sourceSHA256', {}).get(path))
    for source in SOURCES: errors += source_errors((root/source).read_text())
    source = 'Sources/VoxeliaMedical/MedicalCenterline.swift'
    current = (root/source).read_text()
    addition_start = current.index('  /// Exactly the requested number of endpoint-inclusive physical arc stations.')
    addition_end = current.index('  public func frames(maximumStationSpacingMM:', addition_start)
    if current[:addition_start] + current[addition_end:] != before(source):
        errors.append('prior centerline implementation changed')
    addition = re.sub(r'\s+', '', re.sub(r'//[^\n]*', '', current[addition_start:addition_end]))
    expected = ('publicfuncframes(stationCount:Int,maximumStationCount:Int,initialNormal:UnitVector3D)throws->MedicalCenterlineFrames{'
        'tryMedicalCenterlineFrames(centerline:self,geometry:PolylineFrameField3D(path:path,stationCount:stationCount,'
        'maximumStationCount:maximumStationCount,initialNormal:initialNormal))}')
    if addition != expected: errors.append('exact station-count binding differs')
    if replay:
        with tempfile.TemporaryDirectory(prefix='medical-station-count-predecessor-', dir='/tmp') as directory:
            clone = Path(directory)/'source'
            if command(root, 'git', 'clone', '--quiet', '--no-local', '--no-checkout', str(root), str(clone)).returncode:
                return errors + ['predecessor clone failed']
            if command(clone, 'git', 'checkout', '--quiet', '--detach', BASE).returncode:
                return errors + ['predecessor checkout failed']
            for args in [[sys.executable, 'Scripts/check_consolidation_cpr_presentation.py', 'conformance'],
                         [sys.executable, '-m', 'unittest', 'discover', '-s', 'Scripts/Tests',
                          '-p', 'test_check_consolidation_cpr_presentation.py']]:
                if command(clone, *args).returncode: errors.append('exact predecessor verification failed')
    return errors


if __name__ == '__main__':
    if sys.argv[1:] not in (['lint'], ['conformance']): raise SystemExit(2)
    try: errors = evaluate(ROOT, sys.argv[1] == 'conformance')
    except (OSError, ValueError, KeyError) as error:
        print(json.dumps({'status': 'failed', 'reason': str(error)})); raise SystemExit(2)
    print(json.dumps({'gate': 'medical-station-count', 'status': 'fail' if errors else 'pass', 'errors': errors}))
    raise SystemExit(bool(errors))
