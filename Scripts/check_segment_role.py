#!/usr/bin/env python3
# SPDX-License-Identifier: MIT
"""Explicit role meaning with unchanged region admission and historical replay."""
import hashlib
import json
import os
from pathlib import Path
import subprocess
import sys
import tempfile
sys.dont_write_bytecode = True
os.environ['PYTHONDONTWRITEBYTECODE'] = '1'
from check_consolidation_coordinates import command

ROOT = Path(__file__).resolve().parents[1]
BASE = 'a732195f406bffa995b3615679bcef64abf44ce9'
SEGMENT = 'Sources/VoxeliaMedical/MedicalSegmentation.swift'
PLANS = {'Sources/VoxeliaMedical/MedicalSegmentationEditingPlan.swift',
         'Sources/VoxeliaMedical/MedicalSegmentationPlaneCopyPlan.swift'}
TEST = 'Tests/VoxeliaMedicalTests/MedicalSegmentRoleTests.swift'
BOUND = {SEGMENT, TEST} | PLANS
RECORD = 'Governance/SEGMENT_ROLE.json'
LEDGER = 'Governance/REUSE_LEDGER.json'
ALLOWED = BOUND | {RECORD, LEDGER, 'AGENTS.md', 'Scripts/conformance.sh',
    'Scripts/check_segment_role.py', 'Scripts/Tests/test_check_segment_role.py'}


def inventory_errors(paths):
    return [] if set(paths) <= ALLOWED else ['change outside explicit-role inventory']


def segment_errors(before, after):
    additions = [
        '\n/// Explicit producer-supplied meaning, independent of positive membership and\n'
        '/// assessment. It does not select visibility or establish a clinical finding.\n'
        'public enum MedicalSegmentRole: String, Hashable, Sendable {\n'
        '  case region\n  case background\n}\n',
        '  public let role: MedicalSegmentRole\n', '    self.role = role\n']
    restored = after
    for addition in additions:
        if restored.count(addition) != 1:
            return ['explicit role definition differs']
        restored = restored.replace(addition, '')
    signature = ',\n    role: MedicalSegmentRole = .region) throws {'
    if restored.count(signature) != 1:
        return ['default region role changed']
    restored = restored.replace(signature, ') throws {')
    domain = ('    // Default region identity remains byte-for-byte compatible with prior\n'
              '    // documents. Explicit background has a separate semantic domain.\n'
              '    let domain = role == .region ? "voxelia.medical.binary-segment.v1"\n'
              '      : "voxelia.medical.background-segment.v1"\n'
              '    var encoder = CanonicalDigestEncoder(domain: try VoxeliaDigestDomain(domain))')
    if restored.count(domain) != 1:
        return ['role identity domain differs']
    restored = restored.replace(domain,
        '    var encoder = CanonicalDigestEncoder(domain: try VoxeliaDigestDomain("voxelia.medical.binary-segment.v1"))')
    return [] if restored == before else ['prior source/coverage/identity behavior changed']


def plan_errors(before, after):
    added = 'maximumValidationBytes: validationBytes, role: segment.role)'
    return [] if after.count(added) == 1 and after.replace(added,
        'maximumValidationBytes: validationBytes)') == before else ['derived role propagation differs']


def record_errors(record):
    valid = record.get('baseCommit') == BASE and set(record.get('sourceSHA256', {})) == BOUND
    valid = valid and record.get('explicitSegmentRole') is True
    valid = valid and all(record.get(key) is False for key in
                         ['inputProfileExpanded', 'acceptanceClaim', 'releaseClaim'])
    return [] if valid else ['role ownership or qualification claims differ']


def evaluate(root, replay=False):
    def git(*args):
        result = command(root, 'git', *args)
        if result.returncode: raise ValueError('Git reference unavailable')
        return result.stdout
    git('merge-base', '--is-ancestor', BASE, 'HEAD')
    errors = inventory_errors(git('diff', '--name-only', BASE, '--').splitlines()
        + git('ls-files', '--others', '--exclude-standard').splitlines())
    if any(not (root / path).is_file() or (root / path).is_symlink() for path in ALLOWED):
        errors.append('required regular file missing')
    before = lambda path: git('show', BASE + ':' + path)
    errors += segment_errors(before(SEGMENT), (root / SEGMENT).read_text())
    for path in PLANS:
        errors += plan_errors(before(path), (root / path).read_text())
    if not (root / 'AGENTS.md').read_text().startswith(before('AGENTS.md')):
        errors.append('historical authority rewritten')
    prior = json.loads(before(LEDGER))
    ledger = json.loads((root / LEDGER).read_text())
    key = 'items' if 'items' in prior else 'entries'
    if (ledger[key][:-1] != prior[key] or ledger[key][-1].get('id') != 'explicit-segment-role'
            or dict(ledger, **{key: prior[key]}) != prior):
        errors.append('reuse history differs')
    expected = before('Scripts/conformance.sh').replace('check_consolidation_plane_copy', 'check_segment_role')
    if (root / 'Scripts/conformance.sh').read_text() != expected:
        errors.append('conformance routing differs')
    record = json.loads((root / RECORD).read_text())
    errors += record_errors(record)
    for path in BOUND:
        if hashlib.sha256((root / path).read_bytes()).hexdigest() != record.get('sourceSHA256', {}).get(path):
            errors.append('reviewed source digest differs: ' + path)
    if replay:
        with tempfile.TemporaryDirectory(prefix='medical-role-predecessor-', dir='/tmp') as directory:
            clone = Path(directory) / 'source'
            if command(root, 'git', 'clone', '--quiet', '--shared', '--dissociate', '--no-checkout',
                       str(root), str(clone)).returncode:
                return errors + ['predecessor clone failed']
            if command(clone, 'git', 'checkout', '--quiet', '--detach', BASE).returncode:
                return errors + ['predecessor checkout failed']
            result = command(clone, 'sh', 'Scripts/conformance.sh')
            print(json.dumps({'reference': BASE, 'gate': 'conformance', 'exitCode': result.returncode}), flush=True)
            if result.returncode:
                print(result.stdout, flush=True)
                print(result.stderr, flush=True)
                errors.append('exact predecessor verification failed')
    return errors


if __name__ == '__main__':
    if sys.argv[1:] not in (['lint'], ['conformance']): raise SystemExit(2)
    try: errors = evaluate(ROOT, sys.argv[1] == 'conformance')
    except (OSError, ValueError, KeyError, subprocess.SubprocessError) as error:
        print(json.dumps({'status': 'failed', 'reason': str(error)})); raise SystemExit(2)
    print(json.dumps({'gate': 'medical-segment-role', 'status': 'fail' if errors else 'pass', 'errors': errors}))
    raise SystemExit(bool(errors))
