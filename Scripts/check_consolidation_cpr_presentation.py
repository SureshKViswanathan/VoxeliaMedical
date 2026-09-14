#!/usr/bin/env python3
# SPDX-License-Identifier: MIT
"""Medical CPR presentation applicability and shared categorical raster planning."""
import hashlib
import json
import re
import sys
import tempfile
from pathlib import Path

sys.dont_write_bytecode = True
from check_consolidation_coordinates import command

ROOT = Path(__file__).resolve().parents[1]
BASE = '0d8c46d55866335172d1018417082e21e3bfff4f'
CORE = 'd25f09113a15c911ce4a3c1790d6f54dee0e281a'
SOURCES = {'Sources/VoxeliaMedical/MedicalPlanePresentation.swift',
           'Sources/VoxeliaMedical/MedicalSegmentationPlanePlan.swift'}
TEST = 'Tests/VoxeliaMedicalTests/MedicalCPRPresentationTests.swift'
RECORD = 'Governance/CONSOLIDATION_CPR_PRESENTATION.json'
BOUND = SOURCES | {TEST}
ALLOWED = BOUND | {RECORD, 'AGENTS.md', 'Governance/REUSE_LEDGER.json', 'Scripts/conformance.sh',
                  'Scripts/check_consolidation_cpr_presentation.py',
                  'Scripts/Tests/test_check_consolidation_cpr_presentation.py'}
TRUE_CLAIMS = ['sourceAndValueBinding', 'fullSpatialBinding', 'unchangedPlanarIdentity',
               'singleCategoricalPlanner', 'preparedMaskReuse', 'actualCPRPlanIdentity',
               'explicitCategoricalDepth', 'integralReconstructionProof']
FALSE_CLAIMS = ['copiedLegacyCode', 'rendererAdded', 'samplerAdded', 'sourceParsingAdded',
                'productAdopted', 'acceptanceClaim', 'releaseClaim', 'clinicalQualification']


def inventory_errors(paths):
    return [] if set(paths) <= ALLOWED else ['change outside Medical CPR presentation scope']


def source_errors(source):
    code = re.sub(r'/\*.*?\*/|//[^\n]*', '', source, flags=re.S)
    imports = set(re.findall(r'^import (\w+)', code, flags=re.M))
    errors = [] if imports <= {'VoxeliaCore', 'VoxeliaImaging', 'VoxeliaRendering'} else ['unexpected production import']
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
    return [] if valid else ['CPR presentation scope or qualification claim differs']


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
        if (root/path).read_text() != before(path): errors.append('exact owner graph changed')
    prior = json.loads(before('Governance/REUSE_LEDGER.json'))
    ledger = json.loads((root/'Governance/REUSE_LEDGER.json').read_text())
    entries = ledger.get('entries', [])
    if len(entries) != len(prior['entries']) + 1 or dict(ledger, entries=entries[:-1]) != prior:
        errors.append('historical reuse ledger rewritten')
    elif entries[-1].get('copiedCode') is not False: errors.append('legacy code copied')
    expected = before('Scripts/conformance.sh').replace('check_consolidation_cpr', 'check_consolidation_cpr_presentation')
    if (root/'Scripts/conformance.sh').read_text() != expected: errors.append('gate routing differs')
    record = json.loads((root/RECORD).read_text())
    errors += record_errors(record)
    for path in BOUND:
        errors += digest_errors(path, (root/path).read_bytes(), record.get('sourceSHA256', {}).get(path))
    for source in SOURCES: errors += source_errors((root/source).read_text())
    if replay:
        with tempfile.TemporaryDirectory(prefix='medical-cpr-presentation-predecessor-', dir='/tmp') as directory:
            clone = Path(directory)/'source'
            if command(root, 'git', 'clone', '--quiet', '--no-local', '--no-checkout', str(root), str(clone)).returncode:
                return errors + ['predecessor clone failed']
            if command(clone, 'git', 'checkout', '--quiet', '--detach', BASE).returncode:
                return errors + ['predecessor checkout failed']
            for args in [[sys.executable, 'Scripts/check_consolidation_cpr.py', 'conformance'],
                         [sys.executable, '-m', 'unittest', 'discover', '-s', 'Scripts/Tests',
                          '-p', 'test_check_consolidation_cpr.py']]:
                if command(clone, *args).returncode: errors.append('exact predecessor verification failed')
    return errors


if __name__ == '__main__':
    if sys.argv[1:] not in (['lint'], ['conformance']): raise SystemExit(2)
    try: errors = evaluate(ROOT, sys.argv[1] == 'conformance')
    except (OSError, ValueError, KeyError) as error:
        print(json.dumps({'status': 'failed', 'reason': str(error)})); raise SystemExit(2)
    print(json.dumps({'gate': 'medical-cpr-presentation', 'status': 'fail' if errors else 'pass', 'errors': errors}))
    raise SystemExit(bool(errors))
