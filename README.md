# VoxeliaMedical

VoxeliaMedical is the reusable, application-neutral medical-semantics layer of
the Voxelia four-repository programme.

## Status

The `codex/ph00-foundation` branch contains the PH-00 governance,
contract-only Swift package scaffold and reviewed release-manifest promotion
requirement. The library exposes no public capability and contains no medical
algorithm, preset, validation claim or release. The candidate remains untagged,
unreleased and pending the separate PH-00 human exit gate.

## Scope

The Swift package has one product and target named `VoxeliaMedical`, depending
only on the exact VoxeliaCore `0.1.0` requirement resolved to the reviewed Core
promotion SHA. Its authorised future scope includes medical coordinate
conventions, modality semantics,
patient-free anatomical semantic contracts, measurements and uncertainty,
registration specialisations, reusable anatomy or modality presets and
application-neutral findings.

VoxeliaMedical does not own DICOM parsing or interpretation, DICOMKit or
`DICOMAdapter` integration, application types, workflow policy, UI, persistence,
PACS, product defaults, deployment policy or product claims. Synthetic fixture
definitions and generated fixture assets belong to VoxeliaValidation rather
than this production repository.

Medically named presets require an approved reference, attribution and licence
record, declared meaning and intent-derived synthetic tissue tests before they
can be admitted.

The current target contains only an internal SPDX compile marker and fail-closed
ARM64/OS guards. The declared Apple platforms are macOS 15, iOS 18, tvOS 18 and
visionOS 2, using Swift 6 language mode and strict memory-safety checking.

## Local verification

Run `make verify`. Individual stable gates are available as `make build`,
`make test`, `make lint` and `make conformance`. Sanitised JSON results are
written below `.build/ph00/` and are not committed.

## Controlled input

The architecture authority and its acceptance digest are recorded in
[`Docs/CONTROLLED_INPUT.json`](Docs/CONTROLLED_INPUT.json).

## Security and privacy

Report vulnerabilities through the private process in
[`SECURITY.md`](SECURITY.md). Patient-derived data and secrets are prohibited
by [`PRIVACY.md`](PRIVACY.md).

## Licence

VoxeliaMedical is licensed under the [MIT License](LICENSE).
