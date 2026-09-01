# ADR 0008: D93 initial-presentation evidence Core pin

## Status

Accepted as an engineering dependency-compatibility increment.

## Decision

VoxeliaMedical exact-pins canonical VoxeliaCore main commit
`264d46b2cedfa10aace3038a0d416bdb93e7be79`, recorded with source label
`canonical_d93_initial_presentation_evidence_main`.

Core D93 schedules each presentation drawable on the command buffer that
writes it, restoring admissible generation-one display timing while preserving
the renderer-neutral scene, interaction, and resource contracts. VoxeliaMedical
does not interpret presentation timing and changes no medical API, algorithm,
preset, refusal, or meaning.

This dependency-compatibility update supersedes only the live Core revision,
provenance, and notice records.
