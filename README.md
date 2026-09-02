# VoxeliaMedical

VoxeliaMedical is the reusable, application-neutral medical-semantics layer of
the Voxelia four-repository programme.

PH-10 provides patient-free coordinate conventions, modality/scalar profiles,
measurements with uncertainty, landmark registration assessment, calibrated
volume summaries, attributed renderer-neutral CT presets, intent validation,
reusable findings and stable refusal identities.

The PH-12 extension adds Medical-owned interpretation of generic Core unit
directions into cardinal or compound L/R/A/P/S/I labels plus total
axial/coronal/sagittal reference-frame semantics. It imports neither DICOM nor
an adapter; the external Validation host supplies the numeric frame and the
explicit patient-coordinate convention.

The package depends only on the exact accepted VoxeliaCore revision. It does not
parse DICOM, implement a renderer, own UI or application/workflow policy, store
patient data, define product defaults or make clinical claims.

Every rendering preset publishes a versioned deterministic content identity.
An external composition host can bind that exact preset to an explicit
patient-coordinate convention and ask Medical to validate modality and
calibration provenance. The host supplies already interpreted, application-
neutral values; VoxeliaMedical does not read or interpret DICOM attributes.

The CT presets are independently authored by Raster Images India Private Ltd,
licensed under MIT and tested against explicit synthetic tissue-intent probes.
Engineering lessons from OneRender and OneRenderV2 are recorded as knowledge
reuse without a source or runtime dependency.

The additive WLVOI-04 successor publishes versioned Lung, Soft Tissue, Bone and
Brain scalar display presets separately from their optional 3D RGBA/opacity
materials. Compatibility is evaluated against explicit modality, calibrated
value-domain, unit and calibration context and returns one of five typed states
with deterministic reasons. Compatible definitions resolve into a generic Core
`ScalarPresentationMapping`; Medical never owns the active selection.
Brain is intentionally display-only (centre 40, width 80, linear-exact); no 3D
material is inferred or silently borrowed from another preset.
Legacy `MedicalRenderingPreset` material APIs and `MedicalBoneWindowLevel`
remain source-compatible.

Run `make verify` for the complete local gate. Sanitised results are written
below `.build/ph10/` and are not committed.

Patient-derived data and secrets are prohibited by [PRIVACY.md](PRIVACY.md).
Protected real-image qualification remains outside Git and sealed evidence.

VoxeliaMedical is licensed under the [MIT License](LICENSE).
