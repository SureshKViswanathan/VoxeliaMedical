# ADR 0002: PH-10 medical semantics boundary

## Status

Accepted for PH-10 implementation.

## Decision

VoxeliaMedical publishes patient-free medical meaning over exact accepted Core
contracts. It consumes Core's generic spatial, imaging and rendering values but
does not interpret DICOM attributes and does not implement a renderer.

The phase admits coordinate conventions, modality/scalar profiles,
measurement-with-uncertainty algorithms, landmark registration assessment,
calibrated-domain rendering presets, tissue-intent validation, reusable safety
findings and calibrated scalar-volume summaries.

Every preset is independently authored, MIT licensed, attributed to Raster
Images India Private Ltd and declares an exact reference step. The transfer
function is a renderer-neutral `VoxeliaRendering.RenderTransferFunction`.
Product defaults, workflow selection and any claim of clinical suitability are
outside this repository.

## Validation decision

Synthetic geometry, scalar and tissue-intent tests are the durable correctness
oracle. Public de-identified medical images are a protected local robustness
qualification only: admission requires provenance and de-identification checks,
and neither the images nor their paths, identities, metadata, derivatives,
metrics or outcomes enter Git or sealed evidence.

## Reuse decision

OneRender and OneRenderV2 supply engineering lessons, not source dependencies or
copied implementation. `Governance/REUSE_LEDGER.json` records the admitted
lessons and the independent-reimplementation disposition.
