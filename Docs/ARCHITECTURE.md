# VoxeliaMedical architecture

## PH-10 state

PH-10 implements the reusable, application-neutral medical-semantics layer:

```text
VoxeliaMedicalTests --> VoxeliaMedical
                            |
                            +--> VoxeliaCore::VoxeliaCore
                            +--> VoxeliaCore::VoxeliaSpatial
                            +--> VoxeliaCore::VoxeliaImaging
                            +--> VoxeliaCore::VoxeliaRendering
```

All four products come from one exact accepted VoxeliaCore revision. There are
no other package dependencies.

## Capability slices

- Patient-free anatomical coordinate conventions.
- Modality and calibrated-scalar meaning.
- Measurements with units and standard uncertainty.
- Landmark registration specialisations and tolerance assessment.
- Independently authored, attributed, calibrated-domain presets that emit
  renderer-neutral Core transfer functions.
- Versioned deterministic preset content identities.
- Application-neutral preset compatibility requirements for modality,
  coordinate convention and explicit calibration provenance.
- Tissue-intent validation and reusable safety findings.
- Deterministic calibrated scalar-volume summaries.
- Stable Medical refusal identities.

## Excluded ownership

DICOM parsing/attribute interpretation belongs to DICOMAdapter. Rendering
execution belongs to Core. UI, application/workflow policy, persistence, PACS,
product defaults, deployment and clinical claims remain outside all PH-10
Medical APIs.

Synthetic inputs are the durable oracle. Real de-identified images are used
only by a protected local qualification harness after admission checks and
never become repository or evidence material.
