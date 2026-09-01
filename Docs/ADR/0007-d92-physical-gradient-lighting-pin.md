# ADR 0007: D92 physical-gradient lighting Core pin

## Status

Accepted as an engineering dependency-compatibility increment.

## Decision

VoxeliaMedical exact-pins canonical VoxeliaCore main commit
`ddd609577892c95629b98885cc5afd929527b889`, recorded with source label
`canonical_d92_physical_gradient_lighting_main`.

Core D92 adds an explicit renderer-neutral physical-gradient headlight while
preserving the existing unlit initializer, products and domain boundaries.
VoxeliaMedical does not interpret or select lighting and changes no medical
API, algorithm, preset, refusal or meaning.

This dependency-compatibility update supersedes only the live Core revision,
provenance and notice records. No performance, clinical, patient-use, tag,
release or product-integration claim follows from it.
