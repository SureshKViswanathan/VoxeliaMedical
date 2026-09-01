# ADR 0006: D91 resident-presentation evidence Core pin

## Status

Accepted as an engineering dependency-compatibility increment.

## Decision

VoxeliaMedical exact-pins canonical VoxeliaCore main commit
`7927fc3e594046b3db78631fa8f4b1952c799985`, recorded with source label
`canonical_d91_resident_presentation_evidence_main`.

Core D91 corrects resident Metal presentation evidence after the initial
strongly evidenced frame. The update preserves every public Core product and
contract consumed by VoxeliaMedical. It changes no VoxeliaMedical API,
algorithm, preset, refusal, medical meaning, renderer boundary, product policy
or default.

ADRs 0003 through 0005 remain byte-identical historical evidence. This
decision supersedes only the live Core dependency revision and its current
provenance and notice records.

The package must resolve this exact revision and pass its synthetic tests and
conformance suite before promotion. No performance, clinical, patient-use,
tag, release or product-integration claim follows from this dependency update.
