#!/usr/bin/env python3
# SPDX-License-Identifier: MIT
"""Source-bound continuous display delegation; no qualification claim."""
import hashlib
import json
from pathlib import Path
import sys
import tempfile
sys.dont_write_bytecode = True
from check_fractional_segmentation import command

ROOT = Path(__file__).resolve().parents[1]
BASE = 'b3412ab648650e35012f169029977ffc556c375a'
SOURCE = 'Sources/VoxeliaMedical/MedicalContinuousImageFrame.swift'
TEST = 'Tests/VoxeliaMedicalTests/MedicalContinuousImageFrameTests.swift'
RECORD = 'Governance/CONTINUOUS_IMAGE_FRAME.json'
LEDGER = 'Governance/REUSE_LEDGER.json'
PRESENTATION = 'Sources/VoxeliaMedical/MedicalPlanePresentation.swift'
BOUND = {SOURCE, TEST, PRESENTATION}
CORE_BASE = 'acf0def81579f3c4dcbf89c4381e7b056c672073'
CORE = 'de85468e1436d4521af70b1b4916bb239fe05bb4'
PINS = {'Package.swift', 'Package.resolved'}
ALLOWED = BOUND | {RECORD, LEDGER, 'AGENTS.md', 'Scripts/conformance.sh',
    'Scripts/check_continuous_image_frame.py', 'Scripts/Tests/test_check_continuous_image_frame.py'} | PINS


def inventory_errors(paths):
    return [] if set(paths) <= ALLOWED else ['change outside continuous frame inventory']


REQUIRED = {
    SOURCE: ['source.frame.contentIdentity == base.sourceFrameIdentity',
        'mapping = try .init(base: base.geometry',
        'sourceGeometry.location(at: mapping.referencePosition(at: viewportPixel))',
        'sourceGeometry.location(at: location.pixel) == location',
        'source.geometry.contentIdentity == viewport.sourceGeometry.contentIdentity',
        'viewport.mapping.samplingGeometry(maximumRowCount: maximumRowCount)',
        'request = legacy.request.samplingRequest', 'values: .pipeline(source.valuePipeline)'],
    PRESENTATION: ['public func resolve(for plan: MedicalContinuousImageFramePlan',
        'try resolve(request: plan.request, outputValueDomain: plan.outputValueDomain,']
}


def contract_errors(sources):
    errors = []
    for path, required in REQUIRED.items():
        source = sources[path]
        errors += ['missing continuous frame invariant: ' + path + ': ' + token for token in required if token not in source]
        for token in ['import Metal', 'import DICOM', '.storage.byte(', '.storedInteger(', 'fatalError(', 'try!']:
            if token in source:
                errors.append('Medical numerical/format/safety boundary differs: ' + token)
    return errors


def record_errors(record):
    hashes = record.get('sourceSHA256')
    valid = record.get('baseCommit') == BASE and isinstance(hashes, dict) and set(hashes) == BOUND
    valid = valid and record.get('coreOwnsGeometryAndSampling') is True
    valid = valid and record.get('coreBaseCommit') == CORE_BASE
    valid = valid and record.get('verifiedCoreCommit') == CORE
    valid = valid and all(record.get(k) is False for k in ['acceptanceClaim', 'releaseClaim', 'productAdopted'])
    return [] if valid else ['continuous frame claims differ']


def evaluate(root, replay=False):
    def git(*args):
        result = command(root, 'git', *args)
        if result.returncode: raise ValueError('Git input unavailable')
        return result.stdout
    git('merge-base', '--is-ancestor', BASE, 'HEAD')
    errors = inventory_errors(git('diff', '--name-only', BASE, '--').splitlines()
        + git('ls-files', '--others', '--exclude-standard').splitlines())
    if any(not (root / p).is_file() or (root / p).is_symlink() for p in ALLOWED):
        return errors + ['required regular file missing']
    before = lambda p: git('show', BASE + ':' + p)
    if not (root / 'AGENTS.md').read_text().startswith(before('AGENTS.md')):
        errors.append('historical authority rewritten')
    if (root / 'Package.swift').read_text() != before('Package.swift').replace(CORE_BASE, CORE):
        errors.append('manifest differs outside exact Core adoption')
    expected = json.loads(before('Package.resolved'))
    expected.pop('originHash', None)
    expected['pins'][0]['state']['revision'] = CORE
    resolved = json.loads((root / 'Package.resolved').read_text())
    resolved.pop('originHash', None)
    if resolved != expected:
        errors.append('resolved dependency differs')
    prior = json.loads(before(LEDGER))
    ledger = json.loads((root / LEDGER).read_text())
    key = 'items' if 'items' in prior else 'entries'
    if ledger[key][:-1] != prior[key] or ledger[key][-1].get('id') != 'continuous-image-frame':
        errors.append('reuse history differs')
    if dict(ledger, **{key: prior[key]}) != prior:
        errors.append('reuse metadata differs')
    if (root / 'Scripts/conformance.sh').read_text() != before('Scripts/conformance.sh').replace('check_fractional_brush', 'check_continuous_image_frame'):
        errors.append('conformance routing differs')
    presentation = (root / PRESENTATION).read_text()
    added_start = presentation.index('  /// Continuous image display retains')
    added_end = presentation.index('  /// Resolves against the actual curved request', added_start)
    if presentation[:added_start] + presentation[added_end:] != before(PRESENTATION):
        errors.append('historical presentation behavior rewritten')
    record = json.loads((root / RECORD).read_text())
    errors += record_errors(record)
    for path in BOUND:
        if hashlib.sha256((root / path).read_bytes()).hexdigest() != record['sourceSHA256'].get(path):
            errors.append('reviewed digest differs: ' + path)
    errors += contract_errors({p: (root / p).read_text() for p in REQUIRED})
    if replay:
        with tempfile.TemporaryDirectory(prefix='medical-overlay-predecessor-', dir='/tmp') as directory:
            clone = Path(directory) / 'source'
            if command(root, 'git', 'clone', '--quiet', '--shared', '--dissociate', '--no-checkout', str(root), str(clone)).returncode:
                return errors + ['reference clone failed']
            if command(clone, 'git', 'checkout', '--quiet', '--detach', BASE).returncode:
                return errors + ['reference checkout failed']
            result = command(clone, 'sh', 'Scripts/conformance.sh')
            print(json.dumps({'reference': BASE, 'gate': 'conformance', 'exitCode': result.returncode}), flush=True)
            if result.returncode:
                print(result.stdout, result.stderr)
                errors.append('exact predecessor failed')
    return errors


if __name__ == '__main__':
    if sys.argv[1:] not in (['lint'], ['conformance']): raise SystemExit(2)
    try: errors = evaluate(ROOT, replay=sys.argv[1] == 'conformance')
    except (OSError, ValueError, KeyError) as error:
        print(json.dumps({'status': 'failed', 'reason': str(error)})); raise SystemExit(2)
    print(json.dumps({'gate': 'medical-continuous-frame', 'errors': errors}))
    raise SystemExit(bool(errors))
