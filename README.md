# VoxeliaMedical

VoxeliaMedical is the reusable, application-neutral medical-semantics layer of
the Voxelia four-repository programme.

## Status

This repository contains only the accepted PH-00 main-branch baseline. It has
no production implementation, package product, validation claim or release.

## Scope

The planned Swift package begins with one product and target named
`VoxeliaMedical`, depending only on published VoxeliaCore contracts. Its future
scope includes medical coordinate conventions, modality semantics,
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

## Controlled input

The architecture authority and its acceptance digest are recorded in
[`Docs/CONTROLLED_INPUT.json`](Docs/CONTROLLED_INPUT.json).

## Security and privacy

Report vulnerabilities through the private process in
[`SECURITY.md`](SECURITY.md). Patient-derived data and secrets are prohibited
by [`PRIVACY.md`](PRIVACY.md).

## Licence

VoxeliaMedical is licensed under the [MIT License](LICENSE).
