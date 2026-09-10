#!/usr/bin/env python3
# SPDX-License-Identifier: MIT
"""Medical segment applicability over verified Core masks; immutable predecessor replay."""
import hashlib
import json
import re
import sys
import tempfile
from pathlib import Path

sys.dont_write_bytecode = True
from check_consolidation_coordinates import command

ROOT = Path(__file__).resolve().parents[1]
BASE = '47d53c9c0dda2ad56005c025771f731597fe53d5'
PREVIOUS_CORE = '7c645e4f230bc606feb83893074db79e17b9154a'
CORE = '566e76a9495e1f1d25bf91b7373c30f225d900f3'
SOURCE = 'Sources/VoxeliaMedical/MedicalSegmentationDisplayPlan.swift'
PLANE = 'Sources/VoxeliaMedical/MedicalSegmentationPlanePlan.swift'
TEST = 'Tests/VoxeliaMedicalTests/MedicalSegmentationDisplayPlanTests.swift'
RECORD = 'Governance/CONSOLIDATION_SEGMENTATION_DISPLAY.json'
BOUND = {SOURCE, PLANE, TEST}
ALLOWED = BOUND | {RECORD, 'AGENTS.md', 'Governance/REUSE_LEDGER.json',
           'Package.swift', 'Package.resolved', 'Scripts/conformance.sh',
           'Scripts/check_consolidation_segmentation_display.py',
           'Scripts/Tests/test_check_consolidation_segmentation_display.py'}


def inventory_errors(paths):
    return [] if set(paths) <= ALLOWED else ['change outside additive Medical segmentation scope']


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
    code = re.sub(r'\s+', '', re.sub(r'(?m)//[^\n]*', '', source))
    required = ['tryTask.checkCancellation()', 'trysegmentation.reference.validate(reference)', 'maximumSelectedSegments>=0,maximumPackedBytes>=0,maximumWorkingBytes>=0', 'appearances.count<=maximumSelectedSegments,visibility.identifiers.count<=maximumSelectedSegments', 'visibility!=.all,visibility.identifiers.isEmpty', 'selected.insert(appearance.identifier).inserted', 'selected.formUnion(visibility.identifiers)', 'selected.count<=maximumSelectedSegments', 'indices.count==selected.count', 'masks.count.addingReportingOverflow(needsUnion?1:0)', '!fieldCount.overflow,!packed.overflow,packed.partialValue<=maximumPackedBytes', 'visibilityIndices.count>2?2:(needsUnion?1:0)', '!working.overflow,working.partialValue<=maximumWorkingBytes', 'union.combining(masks[index],operation:.union,budget:.init(maximumBytes:first.storage.count))', 'maximumMaskCount:fieldCount.partialValue', 'visibleOutsideMask:visibility.isOutside', 'invertsVisibility:visibility.isOutside', 'maximumAppearanceCount:maximumSelectedSegments', 'derivedMaskBytes=needsUnion?first.storage.count:0', 'workingMaskBytes=working.partialValue', 'assessedVoxelCount=segment.assessedVoxelCount', 'sourceVoxelCount=segment.mask.geometry.dimensions.voxelCount', 'encoder.append(segmentation.contentIdentity)', 'encoder.append(masking.contentIdentity)']
    forbidden = ['importMetal', 'importDICOM', 'importOneRender', 'UnsafePointer',
                 '.storedInteger(', '.byte(at:', '[UInt8]', 'publicletsource:MedicalReformatSource']
    return [] if all(token in code for token in required) and not any(token in code for token in forbidden) else [
        'Medical source/coverage/identity/budget boundary or Core delegation differs']



def plane_errors(source):
    code = re.sub(r'\s+', '', re.sub(r'(?m)//[^\n]*', '', source))
    required = [
        'visibility:isolatedSegment.map{.inside([$0])}??.all',
        'sourceFieldIdentity:reformat.request.field.fieldIdentity',
        'coordinateSpaceIdentity:reformat.prescription.coordinateSpaceIdentity',
        'convention:reformat.prescription.convention',
        'MedicalSegmentationDisplayPlan(segmentation:segmentation,reference:reference',
        'maximumWorkingBytes:maximumWorkingBytes', 'selection:display.masking',
        'case.anySampleInSlab:depth=reformat.slab.depthreduction=.any',
        'case.everySampleInSlab:depth=reformat.slab.depthreduction=.all',
        'depth=try.init(firstOffset:0,lastOffset:0,sampleCount:1)',
        'assessments=display.assessments', 'derivedMaskBytes=display.derivedMaskBytes',
        'workingMaskBytes=display.workingMaskBytes', 'encoder.append(assessment.identifier.rawValue)']
    return [] if all(token in code for token in required) and '.combining(' not in code else ['plane delegation or explicit projection differs']


def record_errors(record):
    valid = record.get('baseCommit') == BASE and record.get('coreRevision') == CORE
    valid = valid and set(record.get('sourceSHA256', {})) == BOUND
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
        'check_consolidation_segmentation_plane', 'check_consolidation_segmentation_display')
    if (root/'Scripts/conformance.sh').read_text() != expected: errors.append('gate routing differs')
    record = json.loads((root/RECORD).read_text())
    errors += record_errors(record)
    for path in BOUND:
        if hashlib.sha256((root/path).read_bytes()).hexdigest() != record.get('sourceSHA256', {}).get(path):
            errors.append('reviewed source digest differs: ' + path)
    errors += source_errors((root/SOURCE).read_text())
    errors += plane_errors((root/PLANE).read_text())
    if replay:
        with tempfile.TemporaryDirectory(prefix='medical-segmentation-predecessor-', dir='/tmp') as directory:
            clone = Path(directory)/'source'
            if command(root, 'git', 'clone', '--quiet', '--no-local', '--no-checkout', str(root), str(clone)).returncode:
                return errors + ['predecessor clone failed']
            if command(clone, 'git', 'checkout', '--quiet', '--detach', BASE).returncode:
                return errors + ['predecessor checkout failed']
            for args in [[sys.executable, 'Scripts/check_consolidation_segmentation_plane.py', 'conformance'],
                         [sys.executable, '-m', 'unittest', 'discover', '-s', 'Scripts/Tests',
                          '-p', 'test_check_consolidation_segmentation_plane.py']]:
                if command(clone, *args).returncode: errors.append('exact predecessor verification failed')
    return errors


if __name__ == '__main__':
    if sys.argv[1:] not in (['lint'], ['conformance']): raise SystemExit(2)
    try: errors = evaluate(ROOT, sys.argv[1] == 'conformance')
    except (OSError, ValueError, KeyError) as error:
        print(json.dumps({'status': 'failed', 'reason': str(error)})); raise SystemExit(2)
    print(json.dumps({'gate': 'medical-segmentation-display', 'status': 'fail' if errors else 'pass', 'errors': errors}))
    raise SystemExit(bool(errors))
