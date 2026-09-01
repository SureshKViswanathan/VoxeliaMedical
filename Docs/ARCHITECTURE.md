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

## WLVOI-04 successor

WLVOI-04 preserves the dependency graph while separating two concepts that the
legacy preset surface represented together:

```text
MedicalDisplayPreset --------> Core ScalarDisplayMapping
MedicalVolumeMaterialPreset -> Core RenderMaterialMapping (optional)
              \                /
        MedicalPresentationPreset
                    |
                    +--> compatibility result
                    +--> Core ScalarPresentationMapping when resolvable
```

Medical owns the Lung, Soft Tissue and Bone names, definition versions,
calibrated CT Hounsfield domain/unit requirements, provenance, compatibility
reasons and validation profiles. Core owns exact window mathematics and active
target-scoped presentation state. An application owns selection and gestures.
Source interpretation remains outside Medical.

The shared cross-ring identity seeds are governed in ADR 0009 and the additive
WLVOI governance records. Source-specific provenance is preserved in the Core
descriptor but intentionally excluded from Medical domain/unit equality.
