# ADR 0008: D93 initial-presentation evidence Core pin

## Status

Accepted as an engineering dependency-compatibility increment.

## Decision

VoxeliaMedical exact-pins canonical VoxeliaCore main commit
`a9e8248ddf88110da70a59d08558c221bcd4a9ce`, recorded with source label
`canonical_d93_initial_presentation_evidence_main`.

Core D93 schedules each presentation drawable on the command buffer that
writes it, restoring admissible generation-one display timing while preserving
the renderer-neutral scene, interaction, and resource contracts. VoxeliaMedical
does not interpret presentation timing and changes no medical API, algorithm,
preset, refusal, or meaning.

No performance, medical-semantic, or product-behavior claim is made here.

This dependency-compatibility update supersedes only the live Core revision,
provenance, and notice records.
