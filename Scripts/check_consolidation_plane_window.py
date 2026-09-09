#!/usr/bin/env python3
# SPDX-License-Identifier: MIT
"""Bounded explicit-window successor with immutable predecessor replay."""
import json
import os
import re
import subprocess
import sys
import tempfile
from pathlib import Path

sys.dont_write_bytecode = True
os.environ['PYTHONDONTWRITEBYTECODE'] = '1'
from check_consolidation_reference_planes import command

ROOT = Path(__file__).resolve().parents[1]
BASE = '46db9191ab82b120660585615fe7bd823fa3d7a7'
CORE = '0556ca1f1b4f0f66407c36aea8d7136016b72e3f'
PREDECESSOR = 'check_consolidation_reference_planes'
CHECKER = 'check_consolidation_plane_window'
SOURCE = 'Sources/VoxeliaMedical/MedicalPlanePresentationAdjustment.swift'
EXISTING = 'Sources/VoxeliaMedical/MedicalPlanePresentation.swift'
RECORD = 'Governance/CONSOLIDATION_PLANE_WINDOW.json'
ALLOWED = {'AGENTS.md', 'Sources/VoxeliaMedical/MedicalPlanePresentation.swift', 'Scripts/Tests/test_check_consolidation_plane_window.py', 'Scripts/conformance.sh', 'Sources/VoxeliaMedical/MedicalPlanePresentationAdjustment.swift', 'Scripts/check_consolidation_plane_window.py', 'Governance/CONSOLIDATION_PLANE_WINDOW.json', 'Tests/VoxeliaMedicalTests/MedicalPlanePresentationAdjustmentTests.swift'}
REQUIRED = ['self.init(try WindowMapping(centre: centre, width: width, function: function))', 'switch mapping', 'value.outputRange, value.polarity', 'postLookup: post', 'var post = original.postLookup', 'polarity: Self.inverted(output.polarity)', 'mapping = try Self.inverted(mapping)', 'windowLevel: nil, isInverted: false']

def source_errors(source):
    code = re.sub(r'(?m)//[^\n]*', '', source)
    errors = []
    if set(re.findall(r'(?m)^\s*import\s+(\w+)', code)) != {'VoxeliaRendering'}:
        errors.append('Medical adjustment dependency boundary differs')
    for token in REQUIRED:
        if ' '.join(token.split()) not in ' '.join(code.split()): errors.append('Core stage delegation missing: ' + token)
    for token in ['DICOM', 'Metal', 'CGImage', 'Task', 'storedInteger(', 'ScalarGridSampling.execute', 'pow(', 'exp(']:
        if token in code: errors.append('interpretation/execution added to Medical')
    return errors


def existing_errors(before, after):
    errors = []
    init = '  public init('
    resolve = '  /// Conservative applicability proof.'
    if before.split(init)[0] != after.split(init)[0] or before.split(resolve)[1:] != after.split(resolve)[1:]:
        errors.append('existing contracts or applicability changed')
    start = '    guard pipeline.outputRange == .normalized'
    if start not in after or '  /// The window expressed' not in after: return ['canonical initializer missing']
    old = before[before.index(start):before.index(resolve)]
    end = '  /// The window expressed'
    new = after[after.index(start):after.index(end)]
    for lhs, rhs in [('sourceFieldIdentity', 'source.field.fieldIdentity'),
                     ('valuePipelineIdentity', 'source.valuePipeline.contentIdentity'),
                     ('inputValueDomain', 'source.valuePipeline.outputDomain')]:
        new = new.replace('self.' + lhs + ' = ' + lhs, lhs + ' = ' + rhs)
    if old != new: errors.append('canonical source/value identity or normalized guard changed')
    for token in ['sourceFieldIdentity: source.field.fieldIdentity',
                  'valuePipelineIdentity: source.valuePipeline.contentIdentity',
                  'inputValueDomain: source.valuePipeline.outputDomain',
                  'pipeline: pipeline, inputContract: inputContract)',
                  'pipeline: outputStyle.pipeline(windowLevel: windowLevel)',
                  'if adjustment == .identity { return self }',
                  'sourceFieldIdentity: sourceFieldIdentity',
                  'valuePipelineIdentity: valuePipelineIdentity, inputValueDomain: inputValueDomain',
                  'pipeline: adjustment.applying(to: pipeline)',
                  'inputContract: adjustment.windowLevel == nil ? inputContract : .continuousScalar']:
        if token not in after: errors.append('adjustment source/applicability binding missing')
    return errors

def inventory_errors(changed):
    return [] if not set(changed) - ALLOWED else ['window successor scope exceeded']


def record_errors(record):
    return [] if record.get('baseCommit') == BASE and record.get('coreRevision') == CORE and all(
        record.get(key) is False for key in ['sourceCopiedFromLegacy', 'activeSelectionMade',
            'inputProfileExpanded', 'acceptanceClaim', 'releaseClaim', 'liveProductAdoptionClaim']) else ['scope claim differs']


def evaluate(root, replay=False):
    errors = []
    def before(path):
        result = command(root, 'git', 'show', BASE + ':' + path)
        if result.returncode: raise ValueError('missing predecessor: ' + path)
        return result.stdout
    if command(root, 'git', 'merge-base', '--is-ancestor', BASE, 'HEAD').returncode:
        errors.append('predecessor not retained')
    delta = command(root, 'git', 'diff', '--name-status', BASE, '--')
    untracked = command(root, 'git', 'ls-files', '--others', '--exclude-standard')
    if delta.returncode or untracked.returncode: return ['inventory unavailable']
    changed = []
    for line in delta.stdout.splitlines():
        parts = line.split('\t')
        if len(parts) != 2 or parts[0] not in {'A', 'M'}: errors.append('deletion/rename outside scope')
        else: changed.append(parts[1])
    errors.extend(inventory_errors(changed + untracked.stdout.splitlines()))
    if any(not (root / path).is_file() for path in ALLOWED): errors.append('required successor file missing')
    for path in ['Package.swift', 'Package.resolved']:
        if (root / path).read_text() != before(path): errors.append('exact dependency graph changed')
    if not (root / 'AGENTS.md').read_text().startswith(before('AGENTS.md')):
        errors.append('historical authority changed')
    if (root / 'Scripts/conformance.sh').read_text() != before('Scripts/conformance.sh').replace(PREDECESSOR, CHECKER):
        errors.append('verification routing changed beyond successor')
    sources = command(root, 'git', 'ls-tree', '-r', '--name-only', BASE, 'Sources')
    if sources.returncode or set(sources.stdout.splitlines()) | {SOURCE} != {
            str(p.relative_to(root)) for p in (root / 'Sources').rglob('*') if p.is_file()}:
        errors.append('actual source inventory differs')
    errors.extend(source_errors((root / SOURCE).read_text()))
    errors.extend(existing_errors(before(EXISTING), (root / EXISTING).read_text()))
    errors.extend(record_errors(json.loads((root / RECORD).read_text())))
    if replay:
        with tempfile.TemporaryDirectory(prefix='plane-window-predecessor-', dir='/tmp') as directory:
            clone = Path(directory) / 'source'
            if command(root, 'git', 'clone', '--quiet', '--no-local', '--no-checkout', str(root), str(clone)).returncode:
                return errors + ['predecessor clone failed']
            if command(clone, 'git', 'checkout', '--quiet', '--detach', BASE).returncode:
                return errors + ['predecessor checkout failed']
            for args in [[sys.executable, 'Scripts/' + PREDECESSOR + '.py', 'conformance'],
                         [sys.executable, '-m', 'unittest', 'discover', '-s', 'Scripts/Tests',
                          '-p', 'test_' + PREDECESSOR + '.py']]:
                result = command(clone, *args)
                print(json.dumps({'predecessor': BASE, 'command': args, 'exitCode': result.returncode}), flush=True)
                if result.returncode: errors.append('exact predecessor verification failed')
    return errors


if __name__ == '__main__':
    if sys.argv[1:] not in (['lint'], ['conformance']): raise SystemExit(2)
    try: errors = evaluate(ROOT, sys.argv[1] == 'conformance')
    except (OSError, ValueError, KeyError, subprocess.TimeoutExpired) as error:
        print(json.dumps({'status': 'failed', 'reason': str(error)})); raise SystemExit(2)
    print(json.dumps({'gate': 'plane-window', 'status': 'fail' if errors else 'pass', 'errors': errors}))
    raise SystemExit(bool(errors))
