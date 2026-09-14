#!/usr/bin/env python3
# SPDX-License-Identifier: MIT
"""Versioned Medical palette data and source applicability; all execution remains Core-owned."""
import hashlib
import re
import json
import os
import subprocess
import sys
import tempfile
from pathlib import Path

sys.dont_write_bytecode = True
os.environ['PYTHONDONTWRITEBYTECODE'] = '1'
from check_consolidation_coordinates import command

ROOT = Path(__file__).resolve().parents[1]
BASE = '765616494d234a590b58593dd5678c1a37bb4dc9'
PREVIOUS_CORE = '53ddb5576f9e41765b0760d169e04800150d330a'
CORE = '0c68749cb87a2d38447b9ab4fc39bbd1de024b91'
RECORD = 'Governance/CONSOLIDATION_PLANE_PALETTES.json'
ALLOWED = {'AGENTS.md', 'Package.swift', 'Package.resolved', 'Scripts/conformance.sh', RECORD,
           'Scripts/check_consolidation_plane_palettes.py',
           'Scripts/Tests/test_check_consolidation_plane_palettes.py'}
BOUND = {'Sources/VoxeliaMedical/MedicalPlanePresentationAdjustment.swift', 'Sources/VoxeliaMedical/MedicalPlanePresentation.swift', 'Tests/VoxeliaMedicalTests/MedicalPlaneColorPaletteTests.swift', 'Sources/VoxeliaMedical/MedicalPlaneColorPalette.swift'}
ALLOWED |= BOUND | {'Governance/REUSE_LEDGER.json'}


def manifest_errors(before, after):
    return [] if before.count(PREVIOUS_CORE) == 1 and after == before.replace(PREVIOUS_CORE, CORE) else [
        'manifest differs beyond the exact Core output-response revision']


def lock_errors(before, after):
    pins = json.loads(json.dumps(before['pins']))
    matches = [p for p in pins if p['identity'] == 'voxeliacore']
    if len(matches) != 1 or matches[0]['state'] != {'revision': PREVIOUS_CORE}:
        return ['predecessor Core lock differs']
    matches[0]['state'] = {'revision': CORE}
    return [] if after.get('pins') == pins and after.get('version') == before['version'] and set(after) == set(before) else [
        'resolved graph differs beyond the Core output-response revision']


def inventory_errors(changed):
    return [] if not set(changed) - ALLOWED else ['Medical palette scope exceeded']


def record_errors(record):
    valid = record.get('baseCommit') == BASE and record.get('coreRevision') == CORE
    valid = valid and set(record.get('sourceSHA256', {})) == BOUND
    valid = valid and all(record.get(k) is True for k in ['medicalBehaviorChanged', 'normalizedDisplayOnly', 'preservesSourcePresentation', 'coreExecutesEveryMapping'])
    valid = valid and all(record.get(k) is False for k in ['copiedLegacyCode', 'sourceValuesChanged', 'rendererAdded', 'inputProfileExpanded', 'productAdopted', 'acceptanceClaim', 'releaseClaim'])
    return [] if valid else ['Medical palette scope or claims differ']


def source_errors(sources):
    compact = lambda text: re.sub(r'\s+', '', re.sub(r'/\*.*?\*/|//[^\n]*', '', text, flags=re.S))
    required = {
      'MedicalPlaneColorPalette.swift': ['pipeline.outputRange==.normalized', 'pipeline.outputMapping==nil',
        'responseCompositionUnavailable', 'mapping:pipeline.mapping,postLookup:pipeline.postLookup',
        'outputMapping:.transferFunction(', 'outputRange:.normalized', 'RenderColorEncoding{.iecSRGB}',
        'casehotIron="hot-iron.v1"', 'casespectrum="spectrum.v1"', 'casecoolWarm="cool-warm.v1"', 'casebone="bone.v1"'],
      'MedicalPlanePresentation.swift': ['request.field.fieldIdentity==sourceFieldIdentity,frameIdentity==sourceFrameIdentity',
        'values.contentIdentity==valuePipelineIdentity', 'outputValueDomain==inputValueDomain',
        'request.interpolation==.nearest,integralReduction', 'mapping=.intensity(pipeline)',
        'encoding=palette.colorEncoding', 'mapping=.rgb(trypalette.mapping(after:pipeline))'],
      'MedicalPlanePresentationAdjustment.swift': ['varfinal=original.outputMapping',
        'final=trySelf.inverted(output)', 'mapping:mapping,postLookup:post,outputMapping:final']}
    errors=[]
    for name, tokens in required.items():
      code=compact(sources[name])
      errors += [name + ': missing invariant ' + token for token in tokens if token not in code]
      for token in ['importMetal', 'importVoxeliaMetal', 'importDICOMAdapter', 'importOneRender', 'sampleVoxel(', 'UInt8(', '.rounded(', 'try!']:
        if token in code: errors.append(name + ': source/renderer/quantization boundary differs')
    return errors


def evaluate(root, replay=False):
    errors = []
    delta = command(root, 'git', 'diff', '--name-only', BASE, '--')
    untracked = command(root, 'git', 'ls-files', '--others', '--exclude-standard')
    if delta.returncode or untracked.returncode: return ['change inventory unavailable']
    errors.extend(inventory_errors(delta.stdout.splitlines() + untracked.stdout.splitlines()))
    if any(not (root / path).is_file() for path in ALLOWED): errors.append('required alignment file missing')
    if command(root, 'git', 'merge-base', '--is-ancestor', BASE, 'HEAD').returncode:
        errors.append('Medical predecessor not retained')
    def before(path):
        result = command(root, 'git', 'show', BASE + ':' + path)
        if result.returncode: raise ValueError('missing predecessor: ' + path)
        return result.stdout
    errors.extend(manifest_errors(before('Package.swift'), (root / 'Package.swift').read_text()))
    errors.extend(lock_errors(json.loads(before('Package.resolved')), json.loads((root / 'Package.resolved').read_text())))
    if not (root / 'AGENTS.md').read_text().startswith(before('AGENTS.md')):
        errors.append('historical authority rewritten')
    errors.extend(record_errors(json.loads((root / RECORD).read_text())))
    expected = before('Scripts/conformance.sh').replace('check_consolidation_plane_precision_alignment', 'check_consolidation_plane_palettes')
    if (root / 'Scripts/conformance.sh').read_text() != expected: errors.append('conformance routing differs')
    record = json.loads((root / RECORD).read_text())
    for path in BOUND:
        if hashlib.sha256((root / path).read_bytes()).hexdigest() != record['sourceSHA256'].get(path): errors.append('reviewed source digest differs: ' + path)
    errors += source_errors({Path(path).name: (root / path).read_text() for path in BOUND if path.startswith('Sources/')})
    prior = json.loads(before('Governance/REUSE_LEDGER.json'))
    ledger = json.loads((root / 'Governance/REUSE_LEDGER.json').read_text())
    entries = ledger.get('entries', [])
    if len(entries) != len(prior['entries']) + 1 or dict(ledger, entries=entries[:-1]) != prior or entries[-1].get('copiedCode') is not False:
        errors.append('conceptual reuse history differs')
    if replay:
        with tempfile.TemporaryDirectory(prefix='medical-plane-precision-predecessor-', dir='/tmp') as directory:
            clone = Path(directory) / 'source'
            if command(root, 'git', 'clone', '--quiet', '--no-local', '--no-checkout', str(root), str(clone)).returncode:
                return errors + ['predecessor clone failed']
            if command(clone, 'git', 'checkout', '--quiet', '--detach', BASE).returncode:
                return errors + ['predecessor checkout failed']
            for args in [[sys.executable, 'Scripts/check_consolidation_plane_precision_alignment.py', 'conformance'],
                         [sys.executable, '-m', 'unittest', 'discover', '-s', 'Scripts/Tests',
                          '-p', 'test_check_consolidation_plane_precision_alignment.py']]:
                if command(clone, *args).returncode: errors.append('exact predecessor verification failed')
    return errors


if __name__ == '__main__':
    if sys.argv[1:] not in (['lint'], ['conformance']): raise SystemExit(2)
    try: errors = evaluate(ROOT, sys.argv[1] == 'conformance')
    except (OSError, ValueError, KeyError, subprocess.TimeoutExpired) as error:
        print(json.dumps({'status': 'failed', 'reason': str(error)})); raise SystemExit(2)
    print(json.dumps({'gate': 'medical-plane-palettes', 'status': 'fail' if errors else 'pass', 'errors': errors}))
    raise SystemExit(bool(errors))
