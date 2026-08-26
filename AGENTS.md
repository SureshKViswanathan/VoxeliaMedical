# VoxeliaMedical agent instructions

These instructions apply to the entire repository. There are no subordinate
agent-instruction files in PH-00.

## Authority and phase

Work is controlled by `VOXELIA-BP-4REPO-001` version 0.2.0 and the digests in
`Docs/CONTROLLED_INPUT.json`. PH-00 authorises governance and a contract-only
package skeleton. It does not authorise medical algorithms, presets,
production semantics, a release, PH-01 work or a clinical claim.

Work on `codex/...` branches. Do not merge to `main`, create or publish a tag,
or declare PH-00 accepted without the separately registered human
exit-authorisation and release process.

## Repository boundary

The only production product and target are named `VoxeliaMedical`. The only
production dependency permitted in PH-00 is VoxeliaCore: development commits
use the exact reviewed revision, while the promotion candidate uses exact
version `0.1.0` and records the resolved Core promotion SHA in governance and
`Package.resolved`.

Do not add DICOM parsing or adapter dependencies, renderer dependencies, user
interface or application concepts, workflow policy, persistence, PACS,
product policy, deployment policy, fixtures, medical algorithms, medically
named presets or public capability. Production and test targets must never
depend on VoxeliaValidation.

The PH-00 source tree contains only an internal SPDX compile marker and the
ARM64/supported-OS compile guards. Any source expansion requires a later
authorised phase and an ownership update.

## Privacy and security

Follow `PRIVACY.md` and `SECURITY.md`. Never commit secrets or patient-derived
material, including material described as masked, anonymised or de-identified.
Only independently generated synthetic fixtures may be admitted later, and
their definitions and assets belong to VoxeliaValidation.

## Required local gates

Run `make verify` before presenting a candidate. The stable commands are:

- `./Scripts/build.sh`
- `./Scripts/test.sh`
- `./Scripts/lint.sh`
- `./Scripts/conformance.sh`
- `./Scripts/verify.sh`

The commands write sanitised machine-readable results beneath `.build/ph00/`.
A failed or unavailable check remains failed or blocked; do not rewrite its
truth state or fabricate evidence.
