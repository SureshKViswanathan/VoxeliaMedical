# ADR 0004: D86 resident-frame parameter-packing Core pin

## Status

Accepted as an engineering dependency-compatibility increment.

## Decision

VoxeliaMedical exact-pins canonical VoxeliaCore main commit
`75da49e31575a1a047a0ebe5669270be52c7f9e8`, recorded with source label
`accepted_post_ph12_d86_resident_frame_parameter_packing_main`.

Core D86 packs resident-frame transfer-function control parameters without
changing the public Core products or contracts consumed by VoxeliaMedical.
This compatibility-only update changes no VoxeliaMedical API, algorithm,
preset, refusal, medical meaning, renderer boundary, product policy or default.

ADR 0003 remains byte-identical historical evidence for the predecessor D83
pin. This decision supersedes only the live Core dependency revision and its
current provenance and notice records.

The package must resolve the exact D86 revision, compile, and pass its complete
synthetic test and conformance suite before promotion. No performance,
clinical, patient-use, tag, release or product-integration claim follows from
this dependency update.
