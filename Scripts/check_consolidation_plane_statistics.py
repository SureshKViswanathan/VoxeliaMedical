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
BASE = '2c1e583129915a550ceeb59ef66ff44fe02fc392'
PREVIOUS_CORE = '5b1c03e9aeca4c775682db89983c5d44b5e58133'
CORE = 'dd839a5277d25c7f3071f46f00076d6f0715266c'
SOURCE = 'Sources/VoxeliaMedical/MedicalPlaneStatisticsPlan.swift'
TEST = 'Tests/VoxeliaMedicalTests/MedicalPlaneStatisticsTests.swift'
RECORD = 'Governance/CONSOLIDATION_PLANE_STATISTICS.json'
SUMMARY = 'Sources/VoxeliaMedical/MedicalPlaneRegion.swift'
ALLOWED = {SOURCE, SUMMARY, TEST, RECORD, 'AGENTS.md', 'Governance/REUSE_LEDGER.json',
           'Package.swift', 'Package.resolved', 'Scripts/conformance.sh',
           'Scripts/check_consolidation_plane_statistics.py',
           'Scripts/Tests/test_check_consolidation_plane_statistics.py'}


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
        'source.frame.plane.field.requireSourceVolume()', 'case.volume(letreference)=region.reference',
        'MedicalSegmentationReference(source:source).validate(reference)',
        'slab.mode==.slice,slab.thicknessMM==0', 'valueDomain==source.valuePipeline.outputDomain',
        'region.reference==.imageFrame(frameIdentity:source.frame.contentIdentity,geometryIdentity:source.geometry.contentIdentity)',
        'region.grid==source.nativeGrid', 'interpolation:.nearest,values:.pipeline(source.valuePipeline)',
        'sampling:.originalImagePixelCentres', 'sampling:.reconstructedPlaneCentres',
        'ScalarPlaneStatistics.preflight(request,budget:budget)',
        'encoder.append(region.contentIdentity)', 'encoder.append(request.contentIdentity)',
        'encoder.append(sampling.rawValue)', 'ScalarPlaneStatistics.execute(request,budget:budget)',
        'tryTask.checkCancellation()return.init(region:region,outputValueDomain:outputValueDomain']
    geometry = compact(summary)
    required_geometry = ['source.coordinateSpaceIdentity==prescription.coordinateSpaceIdentity',
        'source.convention==prescription.convention', 'source.field.requireSourceVolume()',
        'source.frame.plane.field.requireSourceVolume()', 'geometryIdentity:source.geometry.contentIdentity',
        'metric:source.geometry.pixelSpacing', 'reference.append(to:&encoder)',
        'encoder.append(grid.contentIdentity)', 'encoder.append(shape.contentIdentity)',
        'guardletmetricelse', 'metric.rowMillimetres>0,metric.columnMillimetres>0',
        'shape.areaInGridUnits*metric.columnMillimetres*metric.rowMillimetres',
        'standardUncertainty:standardUncertaintySquareMM,unit:.squareMillimeter',
        'calibration:metric.calibration']
    forbidden = ['importMetal', 'importDICOM', 'importOneRender', 'UnsafePointer',
        '.storedInteger(', '.sampleVoxel(', '.calibratedValue(', '.byte(at:', '[UInt8]',
        '.squareRoot()', 'forzin', 'foryin', 'forxin', 'try!', 'displayPixelAspectRatio',
        'standardUncertaintySquareMM:Double=']
    return [] if all(token in code for token in required) and all(
        token in geometry for token in required_geometry) and not any(
        token in code + geometry for token in forbidden) else [
            'Medical region applicability, metric evidence or Core delegation differs']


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
        'check_consolidation_volume_statistics', 'check_consolidation_plane_statistics')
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
            for args in [[sys.executable, 'Scripts/check_consolidation_volume_statistics.py', 'conformance'],
                         [sys.executable, '-m', 'unittest', 'discover', '-s', 'Scripts/Tests',
                          '-p', 'test_check_consolidation_volume_statistics.py']]:
                if command(clone, *args).returncode: errors.append('exact predecessor verification failed')
    return errors


if __name__ == '__main__':
    if sys.argv[1:] not in (['lint'], ['conformance']): raise SystemExit(2)
    try: errors = evaluate(ROOT, sys.argv[1] == 'conformance')
    except (OSError, ValueError, KeyError) as error:
        print(json.dumps({'status': 'failed', 'reason': str(error)})); raise SystemExit(2)
    print(json.dumps({'gate': 'medical-plane-statistics', 'status': 'fail' if errors else 'pass', 'errors': errors}))
    raise SystemExit(bool(errors))
