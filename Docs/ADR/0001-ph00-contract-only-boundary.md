# ADR-0001: Keep PH-00 capability-free

- Status: Accepted for PH-00
- Date: 2026-08-26
- Authority: `VOXELIA-BP-4REPO-001` v0.2.0

## Context

The four-repository programme needs a compilable Medical package to prove the
repository, platform, dependency and governance boundaries before scientific
or medical behaviour is introduced. Moving behaviour into this phase would
make later evidence unable to distinguish architecture bootstrap from semantic
implementation.

## Decision

PH-00 publishes one product and target named `VoxeliaMedical`, plus one test
target. The production target depends only on the published VoxeliaCore product
at an exact revision during development. The reviewed release-manifest
promotion candidate changes that declaration to exact version `0.1.0` while
`Package.resolved` and governance retain the exact Core promotion SHA. Its
source is limited to an internal SPDX compile marker and fail-closed ARM64/OS
guards. It exposes no public symbol and implements no medical algorithm,
preset, semantic model or product behaviour.

A source and manifest boundary scanner rejects prohibited dependencies and
concepts. Any capability addition requires a later authorised phase, explicit
requirement/API ownership and corresponding validation evidence.

## Consequences

The PH-00 library is intentionally not useful to an application. Successful
builds prove only package and boundary mechanics. Future work cannot cite the
compile marker as evidence of medical correctness or clinical suitability.
