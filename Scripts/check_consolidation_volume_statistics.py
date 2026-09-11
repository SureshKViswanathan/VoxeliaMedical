#!/usr/bin/env python3
# SPDX-License-Identifier: MIT
"""Medical source-bound statistics over verified Core reduction; immutable predecessor replay."""
import hashlib
import json
import re
import sys
import tempfile
from pathlib import Path

sys.dont_write_bytecode = True
from check_consolidation_coordinates import command

ROOT = Path(__file__).resolve().parents[1]
BASE = 'a035a3a1accad9e1a9aa1f8a6d23f8399928dc50'
PREVIOUS_CORE = '4060e035cd812ab32cc60f9c76db1a026b259c3c'
CORE = '5b1c03e9aeca4c775682db89983c5d44b5e58133'
SOURCE = 'Sources/VoxeliaMedical/MedicalVolumeStatisticsPlan.swift'
TEST = 'Tests/VoxeliaMedicalTests/MedicalVolumeStatisticsTests.swift'
RECORD = 'Governance/CONSOLIDATION_VOLUME_STATISTICS.json'
SUMMARY = 'Sources/VoxeliaMedical/MedicalVolumeSummary.swift'
ALLOWED = {SOURCE, SUMMARY, TEST, RECORD, 'AGENTS.md', 'Governance/REUSE_LEDGER.json',
           'Package.swift', 'Package.resolved', 'Scripts/conformance.sh',
           'Scripts/check_consolidation_volume_statistics.py',
           'Scripts/Tests/test_check_consolidation_volume_statistics.py'}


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
    def compact(text):
        return re.sub(r'\s+', '', re.sub(r'/\*.*?\*/|//[^\n]*', '', text, flags=re.S))
    code = compact(source)
    required = ['tryTask.checkCancellation()', 'source.field.requireSourceVolume()',
        'valueDomain==source.valuePipeline.outputDomain',
        'reference.validate(segment.reference)',
        'ScalarVolumeStatisticsRequest(field:source.field,values:.pipeline(source.valuePipeline),mask:segment?.mask)',
        'ScalarVolumeStatistics.preflight(request,budget:budget)',
        'assessedVoxelCount=segment?.assessedVoxelCount', 'outputValueDomain=valueDomain',
        'reference.append(to:&encoder)', 'encoder.append(request.contentIdentity)',
        'encoder.append(segment.contentIdentity)',
        'letnumerical=tryScalarVolumeStatistics.execute(request,budget:budget)',
        'tryTask.checkCancellation()return.init(reference:reference,outputValueDomain:outputValueDomain',
        'segmentIdentity:segmentIdentity,assessedVoxelCount:assessedVoxelCount',
        'planIdentity:contentIdentity,numerical:numerical)']
    summary_code = compact(summary)
    required_summary = ['volume.layout.components.indices.contains(component)',
        'volume.layout.components[component].interpretation==.scalar',
        'throwMedicalContractError.scalarComponentRequired',
        'ScalarVolumeStatisticsRequest(field:.init(sourceVolume:volume),component:component,values:.calibrated)',
        'ScalarVolumeStatistics.execute(request,budget:.init(maximumVoxelCount:volume.geometry.dimensions.voxelCount))',
        'guardletstatistics=result.statisticselse{throwMedicalVolumeStatisticsRefusal.emptyPopulation}',
        'sampleCount:statistics.sampleCount', 'minimum:statistics.minimum', 'maximum:statistics.maximum',
        'mean:statistics.mean', 'populationStandardDeviation:statistics.populationStandardDeviation']
    forbidden = ['importMetal', 'importDICOM', 'importOneRender', 'UnsafePointer',
        '.storedInteger(', '.sampleVoxel(', '.calibratedValue(', '.byte(at:', '[UInt8]',
        'sumOfSquaredDifferences', '.squareRoot()', 'forzin', 'foryin', 'forxin']
    return [] if all(token in code for token in required) and all(
        token in summary_code for token in required_summary) and not any(
        token in code + summary_code for token in forbidden) else [
            'Medical statistics applicability, delegation or descriptive semantics differ']


def record_errors(record):
    valid = record.get('baseCommit') == BASE and record.get('coreRevision') == CORE
    valid = valid and set(record.get('sourceSHA256', {})) == {SOURCE, SUMMARY, TEST}
    valid = valid and all(record.get(key) is False for key in [
        'copiedLegacyCode', 'rendererAdded', 'samplerAdded', 'sourceParsingAdded',
        'acceptanceClaim', 'releaseClaim', 'productAdopted'])
    return [] if valid else ['scope, source binding or qualification claim differs']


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
        'check_consolidation_segmentation_generation', 'check_consolidation_volume_statistics')
    if (root/'Scripts/conformance.sh').read_text() != expected: errors.append('gate routing differs')
    record = json.loads((root/RECORD).read_text())
    errors += record_errors(record)
    for path in [SOURCE, SUMMARY, TEST]:
        if hashlib.sha256((root/path).read_bytes()).hexdigest() != record.get('sourceSHA256', {}).get(path):
            errors.append('reviewed source digest differs: ' + path)
    errors += source_errors((root/SOURCE).read_text(), (root/SUMMARY).read_text())
    if replay:
        with tempfile.TemporaryDirectory(prefix='medical-statistics-predecessor-', dir='/tmp') as directory:
            clone = Path(directory)/'source'
            if command(root, 'git', 'clone', '--quiet', '--no-local', '--no-checkout', str(root), str(clone)).returncode:
                return errors + ['predecessor clone failed']
            if command(clone, 'git', 'checkout', '--quiet', '--detach', BASE).returncode:
                return errors + ['predecessor checkout failed']
            for args in [[sys.executable, 'Scripts/check_consolidation_segmentation_generation.py', 'conformance'],
                         [sys.executable, '-m', 'unittest', 'discover', '-s', 'Scripts/Tests',
                          '-p', 'test_check_consolidation_segmentation_generation.py']]:
                if command(clone, *args).returncode: errors.append('exact predecessor verification failed')
    return errors


if __name__ == '__main__':
    if sys.argv[1:] not in (['lint'], ['conformance']): raise SystemExit(2)
    try: errors = evaluate(ROOT, sys.argv[1] == 'conformance')
    except (OSError, ValueError, KeyError) as error:
        print(json.dumps({'status': 'failed', 'reason': str(error)})); raise SystemExit(2)
    print(json.dumps({'gate': 'medical-statistics', 'status': 'fail' if errors else 'pass', 'errors': errors}))
    raise SystemExit(bool(errors))
