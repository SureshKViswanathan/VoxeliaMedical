# VoxeliaMedical agent instructions

These instructions apply to the entire repository.

## Authority and phase

Work is controlled by `VOXELIA-BP-4REPO-001` version 0.2.0 and the digests in
`Docs/CONTROLLED_INPUT.json`. PH-10 authorises reusable, application-neutral
medical semantics over the accepted Core revision recorded there.

Use `codex/...` branches. A candidate may be merged only after all PH-10 gates
pass under the programme's standing merge authority. Do not create or publish a
tag, release, clinical claim or product-integration claim without a separate
explicit release authorisation.

## Repository boundary

The only production product and target are named `VoxeliaMedical`. The only
production package dependency is VoxeliaCore, pinned to the exact accepted
revision. The target may consume the Core, Spatial, Imaging and Rendering
products required by its public contracts.

Medical owns patient-free coordinate conventions, modality/scalar semantics,
measurements and uncertainty, registration specialisations, attributed and
reference-step presets, volume semantics, validation profiles and reusable
safety findings. It does not own DICOM parsing or attribute interpretation,
renderer implementations, UI, application or workflow policy, persistence,
PACS, product defaults, deployment policy or clinical claims.

Never add DICOMKit, DICOMAdapter, VoxeliaValidation, OneRender, OneRenderV2,
OneVoxeliaRender or VTK as a production or test dependency. Knowledge learned
from earlier renderers may inform independently authored contracts and tests
only when recorded in the reuse ledger; do not copy implementation code or
inherit product defaults.

## Preset safety

Every medically named preset must state its intended meaning, attribution,
licence and exact calibrated-domain reference step. Its tissue intent must be
tested with independently generated synthetic probes. Do not silently clamp,
substitute or infer a required tissue band. Transparent control points retain a
meaningful neighbouring hue so later opacity edits do not fabricate colour.

## Privacy and qualification

Follow `PRIVACY.md` and `SECURITY.md`. Patient-derived material, including
masked or de-identified material, never enters Git, build artefacts, logs,
evidence or repository archives. Independently generated synthetic fixtures are
the committed correctness oracle and belong in tests or VoxeliaValidation.

Public de-identified medical images may be used read-only by a protected local
qualification harness only after provenance and DICOM PS3.15 admission checks
pass. The images, local paths, content identities, metadata, derivatives and
image-derived outcomes remain outside this repository and sealed evidence.

## Required local gates

Run `make verify` before presenting a candidate. The stable commands are:

- `./Scripts/build.sh`
- `./Scripts/test.sh`
- `./Scripts/lint.sh`
- `./Scripts/conformance.sh`
- `./Scripts/verify.sh`

The commands write sanitised machine-readable results beneath `.build/ph10/`.
A failed or unavailable check remains failed or blocked.
