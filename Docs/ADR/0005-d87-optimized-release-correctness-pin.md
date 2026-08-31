# ADR 0005: D87 optimized-Release correctness Core pin

## Status

Accepted as an engineering dependency-compatibility increment.

## Decision

VoxeliaMedical exact-pins canonical VoxeliaCore main commit
`2592f0b1a49ff7706918451cebadfc07c219679a`, recorded with source label
`accepted_post_ph12_d87_release_lifetime_correctness_main`.

Core D87 restores separate resident-presentation control, vector, count and
output buffer ownership to contain a reproducible optimized-Release process
termination while preserving the public Core products and contracts consumed
by VoxeliaMedical. This compatibility-only update changes no VoxeliaMedical
API, algorithm, preset, refusal, medical meaning, renderer boundary, product
policy or default. It makes no compiler-causality claim.

ADRs 0003 and 0004 remain byte-identical historical evidence for the D83 and
D86 predecessor pins. This decision supersedes only the live Core dependency
revision and its current provenance and notice records.

The package must resolve the exact D87 revision, compile, and pass its complete
synthetic test and conformance suite before promotion. No performance,
clinical, patient-use, tag, release or product-integration claim follows from
this dependency update.
