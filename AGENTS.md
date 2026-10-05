# VoxeliaMedical agent instructions

These instructions apply to the entire repository.

## Authority and phase

Work is controlled by `VOXELIA-BP-4REPO-001` version 0.2.0 and the digests in
`Docs/CONTROLLED_INPUT.json`. PH-10 authorises reusable, application-neutral
medical semantics over the accepted Core revision recorded there.

Use `codex/...` branches. A candidate may be merged only after all PH-10 gates
pass under the programme's standing merge authority. Do not create or publish a
tag, release, clinical claim or product-integration claim without a separate
explicit release authorisation.

## Repository boundary

The only production product and target are named `VoxeliaMedical`. The only
production package dependency is VoxeliaCore, pinned to the exact accepted
revision. The target may consume the Core, Spatial, Imaging and Rendering
products required by its public contracts.

Medical owns patient-free coordinate conventions, modality/scalar semantics,
measurements and uncertainty, registration specialisations, attributed and
reference-step presets, volume semantics, validation profiles and reusable
safety findings. It does not own DICOM parsing or attribute interpretation,
renderer implementations, UI, application or workflow policy, persistence,
PACS, product defaults, deployment policy or clinical claims.

Never add DICOMKit, DICOMAdapter, VoxeliaValidation, OneRender, OneRenderV2,
OneVoxeliaRender or VTK as a production or test dependency. Knowledge learned
from earlier renderers may inform independently authored contracts and tests
only when recorded in the reuse ledger; do not copy implementation code or
inherit product defaults.

## Preset safety

Every medically named preset must state its intended meaning, attribution,
licence and exact calibrated-domain reference step. Its tissue intent must be
tested with independently generated synthetic probes. Do not silently clamp,
substitute or infer a required tissue band. Transparent control points retain a
meaningful neighbouring hue so later opacity edits do not fabricate colour.

## Privacy and qualification

Follow `PRIVACY.md` and `SECURITY.md`. Patient-derived material, including
masked or de-identified material, never enters Git, build artefacts, logs,
evidence or repository archives. Independently generated synthetic fixtures are
the committed correctness oracle and belong in tests or VoxeliaValidation.

Public de-identified medical images may be used read-only by a protected local
qualification harness only after provenance and DICOM PS3.15 admission checks
pass. The images, local paths, content identities, metadata, derivatives and
image-derived outcomes remain outside this repository and sealed evidence.

## Required local gates

Run `make verify` before presenting a candidate. The stable commands are:

- `./Scripts/build.sh`
- `./Scripts/test.sh`
- `./Scripts/lint.sh`
- `./Scripts/conformance.sh`
- `./Scripts/verify.sh`

The commands write sanitised machine-readable results beneath `.build/ph10/`.
A failed or unavailable check remains failed or blocked.

## WLVOI-04 Medical presentation-ownership successor

The accepted post-PH12 control `WLVOI-2026-09-01-ownership-001`, whose adopted
architecture is bound to SHA-256
`643ae389ea0541b12cf5a6eadea58b233fe7d8e6bf47ccfd051a511cc1df7511`,
authorises the additive WLVOI-04 successor from exact Medical commit
`58d0809bb12d5120b9fbc8eb4684bf5a5f22628a` and tree
`166a903ac3fa6784e3e50e6aa867d6703ae933dd`. The sole production dependency is
the exact Core WLVOI-01/02 candidate commit
`1caeaef93dc637aa6727004b1c67df9da9661ddb` and tree
`25e0e1aa422d680ef2148b99154bcd3f242ab3de`.

WLVOI-04 owns versioned Medical Soft Tissue, Bone and Lung scalar-display
definitions, optional 3D RGBA/opacity material definitions, calibrated
value-domain and unit requirements, deterministic compatibility statuses and
reasons, provenance, validation profiles, and resolution into the generic Core
`ScalarPresentationMapping`. Do not add an unaccepted named preset. Keep the
Bone reference window at centre 400 and width 1800. Preserve all legacy
material control points exactly. Medical interaction ranges are guidance for a
Medical or application convenience type and are never generic Core clamps.

Scalar display/VOI policy and 3D material policy must remain distinct. Medical
does not parse source attributes, select or persist active presentation state,
mutate source pixels, recreate residency, implement a renderer, or import UI.
It returns compatibility and immutable candidate mappings; an application
selects and Core owns target-scoped active state.

Preserve every historical PH-10 through D93 governance record and checker. The
entry checker at `58d0809bb12d5120b9fbc8eb4684bf5a5f22628a` is retained
byte-identically and truthfully qualified: its inherited
`CONF-MED-D92-DECISION` failure compares D93 Core constants with the immutable
D92 ADR and is not claimed to pass. The successor conformance gate replays the
last internally consistent sealed D92 checker at
`3764790c05121c9a40138cd5e637f1b9eb6bb449` in a disposable `--no-local`
checkout; never rewrite either historical checker to accommodate this
successor. This candidate makes no main-merge, tag, release, clinical,
patient-use, product-default or performance claim.

## WLVOI-04A exact Core padding repin

The exact WLVOI-04 candidate `68e1277c0209e805f944588dbe1ffbd53ff5f9d7`,
tree `0acf64b0411cc5ecc023ff3d6fd8c52b60a5306a`, remains the immutable
Medical-semantic predecessor. This dependency-only successor repins its sole
production dependency to exact VoxeliaCore WLVOI-03 commit
`15c063e386f2647f2a6d8959e91ef41068739d53`, tree
`4a84d31edb6aad385131330714ad79178db815cb`.

Do not change Medical production source, preset identities, display/material
policy, tests, historical governance or the predecessor checker. Replay the
predecessor checker only in a disposable exact-commit checkout. The new Core
stored-value exclusion implementation is a renderer-neutral compatibility
addition and does not grant Medical ownership of source padding or parsing.

## WLVOI-FOLLOW-005 Brain named preset

The accepted follow-on programme item `WLVOI-FOLLOW-005` authorises one
additive Medical-owned CT Brain scalar-display preset from exact Medical commit
`5d6833efcd19f487a7b5c2c2a9af99f1b04556ad` and tree
`e5fc76d5478da92d23cb1c8a861bfe356b043c21`. Preserve every prior preset and
all historical governance and checkers.

The definition is version 1.0.0, centre 40, width 80, linear-exact, and requires
explicit calibrated Hounsfield values. It is display-only: do not invent,
borrow or silently infer a 3D RGBA/opacity material. Medical owns its name,
compatibility, provenance and immutable candidate mapping; Core owns generic
mapping mathematics and target state, and the product owns selection. Validate
with deterministic synthetic analytical probes, replay the WLVOI-04A
predecessor in a disposable no-local checkout, and make no release, clinical or
patient-use claim.

## Surface-shading confidence successor

The product owner's 2026-09-04 instruction to correct visible grain in the
integrated Voxelia 3D presentation within the Voxelia stack authorises branch
`claude/surface-shading-confidence` from exact Medical commit
`4f20042205a053a26e2fb3b1aa0f74ab8021120e` and tree `eb7a146a9e0d2bae988f09193cc9b118eb65f272`. It repins the sole production
dependency to VoxeliaCore constant field interpolation correction successor
`1c4b970f69d9becd8fcc5f9098eb30cccff34247`.

Medical owns the CT meaning of headlight confidence: `MedicalSurfaceShadingPolicy`
(ramp in Hounsfield units per millimetre, central-difference stencil radius in
voxels, attributed rationale) is carried by the optional 3D material and resolves
into Core's `RenderMaterialMapping.headlightPolicy`. Lung and Soft Tissue use
200 HU/mm over a two-voxel stencil; Bone declares no policy and keeps Core's
historical hard shading over a one-voxel stencil (the owner judged the wider
stencil to soften cortical and trabecular edges on thin-slice bone-kernel CT,
2026-09-06); Brain remains display-only. Numeric validation is delegated to
Core so the contracts cannot drift. Preserve every legacy material control point,
display window, prior preset, historical governance record and checker. This
candidate makes no main-merge, tag, release, clinical, patient-use,
product-default or performance claim.

## Presentation-field successor

- The product owner's 2026-09-06 direction that both the interactive and the
  settled CT presentation read one reduced field authorizes
  `MedicalPresentationFieldPolicy` on branch `claude/surface-shading-confidence`:
  Medical owns the CT target voxel size (one millimetre isotropic, with its
  rationale); Core owns the box-reduction mechanism and the nearest-factor
  derivation (`ScalarVolumeReductionFactors.nearest`), to which numeric
  validation is delegated. Series at or above the target keep their native
  sampling. No material, display or shading value changes.

## Presentation-field support-exclusion successor

The product owner's 2026-09-07 instruction that the integrated Voxelia 3D
presentation still fall short of the quality bar, with the patient support
rendering through the mineralised-tissue material, authorises
`MedicalPresentationSupportExclusionPolicy` on branch
`claude/surface-shading-confidence`. Medical owns the CT values: structure
from -500 HU, cortical bone from +700 HU with at least one cubic centimetre
(1,000 one-millimetre voxels) anchoring the patient and retaining any
bone-bearing structure, a spanning structure touching at least two field
faces, and at most 30 % of structure excluded. Core owns the mechanism
(`ScalarVolumeSupportExclusion`) and the numeric validation; Medical validates
only its rationale. Measured on one thin-kernel whole-spine series the couch
held 60 voxels at or above +700 HU where the body held 868,494, while at
+300 HU the couch held 663,646: the cortical anchor is what tells a composite
support from bone-bearing anatomy. This is a rendering-quality value, not a
performance, diagnostic, clinical, patient-use, release or distribution claim.

## Bone opacity-onset successor

The product owner's 2026-09-07 instruction that the integrated Voxelia 3D
presentation still fall short of the quality bar, with a residual veil over the
mineralised anatomy once the patient support is excluded, authorises Bone
presentation preset revision 1.1.0 on branch `claude/surface-shading-confidence`.
Medical owns the CT value: the Bone material's opacity onset moves from +120 HU
to +200 HU, an `enhanced parenchyma` intent probe at +150 HU (opacity exactly 0)
guards it, and every knot from +250 HU upward, the colour, the absence of a
surface-shading policy and the 400/1800 display window are unchanged. The
revision is part of the provenance and content identity so no consumer can
mistake the revised material for the 1.0.0 definition; Lung, Soft Tissue and
Brain stay at 1.0.0. Core owns the mapping mathematics. Measured headlessly on
one thin-kernel whole-spine series the soft-tissue veil energy under the Bone
material fell from 0.061 to 0.015 with the bone surface unchanged. This is a
rendering-quality value, not a performance, diagnostic, clinical, patient-use,
release or distribution claim.


## Bone preview-only shading successor

The owner's 2026-09-07 request to reduce zoom/rotation grain without slower
interaction authorizes `codex/voxelia-bone-preview-shading`. Bone presentation
revision 1.2.0 keeps its primary one-voxel hard headlight, opacity knots, colours
and display window. Medical supplies a two-voxel alternate only for an explicit
Core preview quality commitment. This preserves the prior decision against
widening settled Bone shading. Core owns numerical validation and execution;
Raster owns entering and ending preview quality. The new value is bound in
Medical provenance/content identity and passed through Bone W/L mappings.
Other presets retain their prior values. Update exact Core pins and append
successor governance; preserve protected licence and historical records.
Studies and derived measurements stay outside Git. Verification does not
constitute clinical, patient-use, performance or release authorization.

## Current-frame reconstruction dependency alignment

The owner's 2026-09-07 request to remove remaining motion grain authorizes an
exact Core repin for its generic current-frame reconstruction option. Medical
source and every preset value stay unchanged. Preserve prior verification
records and add the current dependency record; the consumer owns selection.

## Reconstruction cost dependency alignment

The same unchanged-speed instruction authorizes the 2026-09-08 Core cost
correction repin. Preserve the earlier dependency record, all Medical source
and preset values; append the exact new dependency and verification record.

## Display quantization dependency alignment

The owner's 2026-09-08 request to remove persistent rings and optimize Spin
authorizes an exact Core dependency alignment on `codex/voxelia-rings-dependency`.
Preserve all Medical source, preset and material values and prior records.

## Interior-gradient dependency successor (2026-09-08)

The existing owner instruction also admits exact Core `e257a6bb3f52b4c58a212a5bd21d38119fc99423`
for shared interior-gradient execution. This is dependency alignment only; all
Medical source, material values and preset identities remain unchanged.

## Bone lighting-field successor (2026-09-08)

The owner's request to remove rings both at rest and during Spin authorizes
Bone presentation revision 1.3.0 on the current candidate branch. Medical
selects Core's explicit seven-tap binomial field for surface gradients only.
This supersedes the preceding source/value freeze solely for that selection,
its rationale and provenance identity. Preserve source values, opacity knots,
colours, window and existing gradient stencil values; other presets retain
their definitions and version. Core owns filtering, resource admission and
execution; Raster binds the committed field at publication. Add independent
mapping/identity witnesses and exact dependency governance. Local visual
checks remain private; no clinical, release or universal performance claim.

## Contour reconstruction dependency alignment (2026-09-08)

The continued owner instruction permits exact Core `6ffe80d4441744770f9b2b00bf285f953fef278d`
for generic current-frame reconstruction and shared gradient loads. Medical
source and policies remain unchanged; Raster owns the quality selection.
Preserve historical records, correcting the prior dependency tree transcription.

## Unified Voxelia consolidation — owner-adopted target, 2026-09-08

The owner requested completion of the unified Core / Medical / DICOM Adapter
architecture. This first successor aligns only the exact Core dependency with
the independently implemented generic area-reduction operator. Production
sources, tests, existing governance records and historical checkers remain
unchanged. The successor checker enforces that bounded diff and replays the
previous checker and its mutation tests at the recorded predecessor commit.
All existing layer, source-fidelity, privacy and dependency boundaries remain
mandatory. The update makes no release or clinical qualification claim.

## Unified consolidation — source-resolution reformat planning

The same owner-adopted milestone authorizes source-only Medical MPR and slab
prescriptions from Medical bbcbe31f45993e23206e09d85173e5a53bb2b4ca.
This supersedes the preceding dependency-only scope only for the independently
authored reformat source, plane, slab and plan contracts and focused tests.
Core 376d703bc2eae3c8ddd1a6d92cc1121c8589b7a9 owns the shared sampler and
bounded grid/depth execution. Medical owns radiological axes, spatial
applicability and the calibrated coverage profile; it adds no sampler, renderer,
resource owner, source-format interpretation or presentation loop. Preserve
existing source, presets, checkers and historical records. A successor gate
checks the new scope and replays the prior checker at its exact revision.
Local passage does not qualify product cutover, release or clinical use.

## Consolidation scalar-stage dependency alignment

The same owner milestone now aligns only the exact Core dependency to
9fdf19d2e481992b831933681fd69d72508678da so the cross-layer qualification host
can combine source-resolution Medical prescriptions with the Adapter's ordered
scalar presentation translation. Medical production source, presets and tests
remain unchanged. The current bounded checker replays the reformat predecessor
at ce72fe8a18e79968076efad52d5cbbe48db2e17d. This supplies no new display response,
renderer, modality or selection policy and makes no product-cutover claim.

## Consolidation shared-context dependency alignment

The same full owner milestone aligns Core to
1733b938f62b6bd8e676900f8677483b1d47ca44 for the coherent plane/volume application
integration. This successor changes only the exact dependency, resolver lock
and bounded governance. Medical source, presets, tests and module dependencies
remain unchanged; Medical adds no rendering backend or GPU owner. Replay the
scalar-stage alignment checker at b7dd870ff4178a46549ac9f18bb93e03b017cf12.
Owner verification is distinct from product cutover and full qualification.

## Consolidation plane presentation applicability

The same full owner milestone adds source-bound Medical plane presentation
alternatives and explicit uncalibrated grayscale response on Core 1733b938.
Medical checks the already-interpreted input domain against the reformat plan;
it refuses integral-only inputs for linear interpolation or multi-sample means.
Nearest slice/extrema may retain an established integral source promise. It
selects no active alternative, changes no sampling policy and implements no
mapping mathematics, renderer, DICOM interpretation or device calibration.
Preserve every existing source, preset, test and dependency byte. Replay the
context-alignment predecessor at dbd9027d99d3ca383cef449f56c39915df7fe58e.

## Consolidation shared plane viewport

The same full owner milestone adds an immutable Medical viewport binding from
Medical 34ee1bd29bfd06972436492abe8454d67a597403. Core owns physical fit, exact
quarter turns, reflections, zoom, pan and the common sampling/pointer mapping.
Medical retains coordinate-space identity and convention and derives labels
from the actual output axes. It selects no source, slab, presentation, gesture
or device policy. Align only the exact verified Core viewport revision; keep
all existing Medical source, presets, tests, checkers and records unchanged.
Replay the plane-applicability predecessor at its exact entry revision. Local
verification supplies no product-cutover, release or clinical qualification.

## Consolidation whole-source reference framing

The same full owner milestone adds complete original-source reference stacks
from Medical 74b094542d94defa0b8c5446028790f6d18f5093. Core owns complete-support
projection, bounded count/spacing derivation and grid construction. Medical
uses the established radiological axes and binds source, space and convention.
Extract the existing radiological frame without changing explicit-plane or slab
behavior; preserve every other source, preset, test and historical checker.
The application supplies sampling/count maxima and selects the active plane.
No source parsing, renderer, inherited cap or silent coarsening is introduced.
Align the exact verified Core successor and replay the viewport predecessor.
Local verification is not product-cutover, clinical, patient-use or release authority.

## Consolidation explicit plane windowing

The full owner-adopted milestone authorizes this successor from 46db9191ab82b120660585615fe7bd823fa3d7a7.
Medical adds explicit immutable window/level and final inversion over Core mappings.
Preserve calibrated-source binding, normalized output and the existing integral-input
applicability proof. An explicit window replaces only classification; output LUT
and polarity survive. No source VOI or default window is required. Canonical
construction is shared; presets and existing tests remain unchanged.
Core remains exactly 0556ca1f1b4f0f66407c36aea8d7136016b72e3f. Preserve all historical
checkers and records and replay the exact predecessor. Product adoption, clinical
qualification, performance and release remain separate unfinished work.

## Consolidation continuous geometry

The full owner milestone and POC clarification authorize Core coordinate adoption
at 82b4b56a0f928f60c7cbb082e2714d626ae7bb8e. Medical owns source-bound locations,
physical measurements and projection-depth applicability. Adapter translation
and source admission remain unchanged. Verify owner boundaries and all tests;
local verification does not confer product parity or release qualification.

## Consolidation individual image frames

The full owner milestone authorizes original image-frame semantics independently
of spatial volume admission. Core 0d8c72c11902eeb1f96f60459754b62d32095e3d supplies
the exact source-plane grid and separate display aspect. Medical binds source
frames, value pipelines, optional metric/patient evidence and presentation
applicability; it never invents patient geometry from display geometry. Reuse the
existing window/level, inversion, measurement, orientation and integral-input
checks. No source-format parser, backend, active display state, default window or
resource owner is introduced. Preserve historical source evidence and replay the
coordinate predecessor at 9953e4a41d211214de9771e21af15f2af040bc69. Independently
written synthetic tests and a conceptual reuse entry accompany this successor.
Full owner verification is required; product adoption and full parity remain open.

## Consolidation shared-context readback alignment

The continuing full milestone authorizes dependency-only alignment to verified
Core 63969e0216499ea00954dba17940ae6c3c70201d. Preserve all owner Sources and Tests,
input profiles, translation/domain behavior and other dependency pins. Replay the
exact predecessor f61efb06ab98943618252a799414be3c2f9f4431. Run full owner verification;
this alignment does not claim product snapshot adoption, parity or release.

## Consolidation native presentation retry alignment

The full owner milestone authorizes dependency-only alignment to verified Core
7fe568f4af7204418189854ffb33c0622768ddaf from 4e8d509302cd99c5143556d7cca35195f4f2723b.
Preserve all Sources and Tests, input profiles, domain/translation semantics and
other dependency pins. Replay the exact predecessor alignment and run full owner
verification. The Core fix stays in the rendering backend; no rendering or retry
policy moves into this owner. Product adoption and final parity remain pending.

## Consolidation source-bound frame probes

The continuing full owner milestone authorizes additive nearest-source-pixel
probe plans from f7541da6b653125e5f5f2f522f7bac9a286de27b. Medical binds original
frame locations, stored/calibrated output identities and recognized medical
units. Core executes both bounded one-sample requests and owns interpolation,
exclusion and value transforms. No sampler, decoder, renderer, UI, active
selection or resource owner is added. Existing source, presets, tests and exact
Core pins remain unchanged. Preserve and replay the prior alignment checker.
Full owner verification is required; product integration and final parity remain
separate pending work under the same goal.

## Consolidation source-bound frame intersections

The full owner milestone authorizes Medical frame intersection from
963c47f767b9de9ddb3525d1196c2514277039bb on verified Core
5622551f165f93ef8cf4b8f3046064058ee33790. Medical validates matching interpreted
coordinate space/convention, metric evidence, original frame bounds and exact
location identity. Core owns the independently verified generic bounded kernel;
caller tolerances have explicit millimetre meaning and no default is selected.
Expose only read-only dimensions on existing Medical frame geometry; retain all
other source, presets, tests, package structure and predecessor records/checks.
Record conceptual reuse without copying legacy code and replay the exact prior
checker. Full owner verification precedes product adoption; local passage does
not establish product parity, clinical or release qualification.

## Consolidation full-depth reference projection

The full owner milestone authorizes additive full-depth Medical planning from
d0c4e09fc05287c4436e29174cbd4f63647a4581. Centre the complete original reference
stack sample-centre range, retain source identity, and compile MIP/MinIP/AIP
through existing Medical slab plans and Core execution. Sampling limits remain
explicit; no renderer, sampler, copied legacy source or silent coarsening is
authorized here. Existing sources/tests, package pins and historical checks
remain fixed. Append reuse evidence and replay the exact predecessor. Full
owner verification precedes adoption; product integration and parity remain open.

## Consolidation calibrated angle measurements

The full owner milestone authorizes angle measurements from 980d138e9a93dd1f8851038f1df8d87970c20321
on verified Core 57791bd7d05c06d83c324c017a807d2332b3239e. Medical owns source and metric
applicability, degree units and explicitly supplied angular uncertainty. Core
owns generic vector-angle mathematics. Append angle extensions without rewriting
existing image/frame geometry; preserve presets, prior checks and records. Align
only the exact Core pin, append conceptual reuse and replay the exact predecessor.
Full owner verification is required before product adoption. No rendering, DICOM
interpretation, UI, clinical or release claim is introduced.

## Consolidation source-bound reference navigation

The full milestone authorizes additive navigation from 5b49ad13fb54c99d6d40b8febe12c089fec1144d.
Use Core sample-centre bounds and affine mapping for the continuous source
centre. Reuse Medical projection/location validation when preserving lateral
position on a new reference plane; outside-source/plane coordinates must refuse.
No voxel clamp, active selection, rendering, source parsing or dependency change
is included. Preserve preceding geometry as an exact prefix and replay the
previous checker. Full owner verification precedes product adoption.

## Consolidation generic camera Core alignment

The full owner milestone authorizes dependency-only alignment from
1ec0b14a5c86a5aff04d87a74d3649c04ef7fea8 to verified Core 61df07c7c1f6da15253e3742b3e54b9badbafbbe.
Preserve all owner sources, tests, input profiles, domain/translation behavior
and other dependencies. Camera mathematics remain Core-owned; no camera policy
or rendering behavior moves into this owner. Replay the exact predecessor and
run full owner verification before product adoption. No release or parity claim
follows from this dependency alignment.

## Consolidation voxel camera fitting Core alignment

The full owner milestone authorizes dependency-only alignment from 73bc3b8189a539fbdeabce749350fe01c7f84ef9
to fully verified Core bcddd171e0f0fc30185aec7e48e07979ba032980. Preserve all owner sources, tests,
input profiles and other dependencies. Generic voxel-support camera fitting
remains Core-owned. Replay the exact predecessor and complete owner verification
before product adoption. This alignment adds no domain interpretation, rendering
path, source-format behavior or release/qualification claim.

## Consolidation anatomical volume camera presets

The full owner milestone authorizes additive Medical camera policy from c450d005ad88794b6052d01a0735f86ac6e74674.
Compose existing radiological frames into six explicit viewing sides; preserve
patient convention identity, anatomical up and handedness refusal. Core owns all
fit/projection/orbit arithmetic; no source interpretation, rendering, default
padding or acquisition-axis heuristic moves into Medical. Preserve earlier
sources/tests, package graph and records. Append conceptual reuse, independently
validate directions and oblique/reflected voxel geometry, and replay the exact
predecessor. Full owner verification is required before product adoption.


## Consolidation camera raster Core alignment

The full owner milestone authorizes dependency-only alignment from 65d5f8d929217ee1f71e07653bb30640be9db355
to fully verified Core 440df3538e6a369411a04087c5823507d3d780e2. Preserve owner sources, tests,
input profiles, translation behavior and all other dependency pins. Raster
preservation remains generic Core geometry. Replay the exact predecessor and
complete full owner verification before product adoption. No new domain policy,
rendering path, qualification or release claim follows from this alignment.


## Consolidation camera viewport Core alignment

The full owner milestone authorizes dependency-only alignment from f7d81ba8c88aff9c084046ef703fdf2d9e9aff49
to verified Core 68a355e4f8aff10af2002a6683def703d833a8ed. Preserve all owner sources/tests,
input profiles, domain behavior, other pins and verification drivers. Core owns
vertical-framing/pixel-aspect-preserving viewport changes. Replay the exact
predecessor and complete owner verification before product adoption. No new
medical or DICOM interpretation, rendering path or qualification is introduced.


## Consolidation voxel-region Core alignment

The full owner milestone authorizes dependency-only alignment from 1c320c774cf9e01d4c5488e0ff5fe380c7b48523
to verified Core c904e2dbd9ee4f9edc53a5c78beaa11e266e5e30. Preserve all owner sources/tests,
input profiles, domain behavior, other pins and verification drivers. Generic
non-destructive crop selection, projection and execution remain Core-owned.
Replay the exact predecessor and complete owner verification before product
adoption. No new medical/DICOM meaning, rendering path or qualification follows.


## Consolidation world-space clipping Core alignment

The full owner milestone authorizes dependency-only alignment from 68bf0066ff9d748524c7ab00de33494f61d7aab8
to verified Core 76c2576f2e20e84cde295840259ebfdd3ae82205. Preserve all owner sources/tests,
input profiles, domain behavior, other pins and verification drivers. Generic
half-space and polygonal-prism clipping, camera construction and execution remain
Core-owned. Replay the exact predecessor and complete owner verification before
product adoption. No new medical/DICOM meaning, rendering path or qualification
follows from this alignment.


## Consolidation source-bound binary segmentation

The full owner milestone authorizes additive Medical segmentation from 3b46af5e15e99af68940d21fffb0f4a54fb754a8
on fully verified Core c4bc0933e0a14395009d4afcad57129610a43463. This supersedes the preceding
dependency-only scope for source/space/convention admission, assessment coverage,
segment identities, overlap-preserving sets and discrete medical volume units.
Core owns packed storage, mask algebra and categorical sampling. Preserve all
prior sources, tests, presets, historical records and checkers; change only the
exact Core pin, append reuse evidence and replay the exact predecessor. No source
parsing, automatic registration, renderer, UI or active selection moves here.
Run full owner verification before downstream adoption; product integration,
qualification and legacy removal remain separate unfinished milestone work.


## Consolidation volume-mask Core alignment

The full owner milestone authorizes dependency-only alignment from da1ac9c145ea6624a05371452c659301913f73b2
to fully verified Core f8481ca67daf1477859cd936e358304e47b37a75. Preserve all owner sources/tests,
input profiles, source/coverage semantics and other dependency pins. Generic mask
sampling, compositing and GPU resource ownership remain in Core. Replay the exact
segmentation predecessor and run full owner verification before product adoption.
No new medical/DICOM interpretation, active segmentation, renderer or qualification
claim follows from this alignment.


## Consolidation plane-mask Core alignment

The full owner milestone authorizes dependency-only alignment from 4405402e828de40550fc657c4efc3a4ddbf3a311
to fully verified Core 7c645e4f230bc606feb83893074db79e17b9154a. Preserve all owner sources,
tests, input profiles, source/coverage semantics and other pins. Generic plane
mask sampling, compositing and resource ownership remain Core responsibilities.
Replay the exact predecessor and run full owner verification before product
adoption. This alignment introduces no medical or DICOM interpretation, active
2D segmentation, rendering path or qualification claim.


## Consolidation source-bound segmentation plane planning

The full owner milestone authorizes additive Medical plane planning from a4483066061d5716382d6d93fa4d6283846475d0
on verified Core 7c645e4f230bc606feb83893074db79e17b9154a. This supersedes dependency-only
scope for selecting admitted Medical segment identifiers and mapping explicit
reference-plane, any-slab-sample or every-slab-sample intent to Core masking.
Bind the original source, coordinate space and complete convention before
selection. Preserve assessment facts; absence of projected membership is not a
negative assessment. Keep canonical packed-data order separate from caller
appearance order, impose selected-count/payload limits, and share original masks.

Core owns sampling, compositing, resources and presentation. Do not parse source
data, infer an intensity-winner overlay or introduce a renderer here. Preserve
all prior sources/tests, dependency pins, graph and historical records/checkers.
Append conceptual reuse, replay the exact predecessor and complete full owner
verification before product adoption. Native selection/history, broader input
profiles, visual/performance qualification and legacy exits remain pending.


## Consolidation shared segmentation display planning

The full owner milestone authorizes shared Medical multi-segment inside/outside
selection from 47d53c9c0dda2ad56005c025771f731597fe53d5, on fully verified Core
566e76a9495e1f1d25bf91b7373c30f225d900f3. Move Medical appearance and assessment contracts
into the shared display plan; the plane plan delegates source applicability and
selection while retaining explicit categorical depth policy. Preserve old single
isolation identity and source compatibility through delegation. Validate source,
patient space, full convention, identifier counts, union output and peak temporary
bytes before Core mask algebra. Canonical mask order is independent of appearance;
inside/outside reuse the same union data and Core complements after projection.
Do not add pixel loops, a renderer, source parsing or DICOM dependencies. Preserve
all historical tests and checks, append conceptual reuse and replay the exact
predecessor. Full owner verification and four platform builds precede product
adoption; this increment alone does not establish product parity or release.


## Consolidation reusable segmentation display data

The full owner milestone authorizes separating immutable prepared display data
from style/visibility planning at fe0d9a533d2ac84ea6426af5f2166fdf2aacd377.
Core stays at verified 566e76a9495e1f1d25bf91b7373c30f225d900f3. Only prepared-data
construction invokes Core union algebra; appearance, inside/outside and plane
reuse validate source/space/full convention and exact selected identifier sets.
Keep canonical data independent of style, preserve prior plan identities and
assessment facts, and expose exact derived/peak preparation payload for bounded
host lifetime accounting. Do not add rendering, sampling, pixel loops or a cache
owner to Medical. Preserve historical tests/checks and the dependency graph;
replay the exact predecessor and complete full verification and all four platform
builds before downstream adoption. Product asynchronous preparation, aggregate
cache accounting and native multi-selection remain part of the active milestone.


## Consolidation source-bound generated segmentation

The full owner milestone authorizes generated threshold and seeded segments from
311ced8fa6e27450f0abcfe98c30a9871a93f445, using fully verified Core 4060e035cd812ab32cc60f9c76db1a026b259c3c.
Medical binds original source, complete coordinate reference, declared numerical
value domain and provenance; Core executes every voxel scan and connectivity
operation. Thresholds and tolerances use the interpreted source value pipeline,
never active windowing or a reduced presentation field. Reject domain mismatch
and seeds without included numerical input; an included seed outside a threshold
may return an empty segment. Missing input remains explicit unassessed coverage.

Admit both generated packed masks and the larger of Core temporary work and
Medical subset-validation scratch before generation. Core execution scratch ends
before validation. Return the existing MedicalBinarySegment, preserving shared
display semantics and avoiding a parallel catalog or renderer. Hosts own async
execution, reservations, cancellation and publication. Preserve every existing
source, test, preset and historical record/checker; change only the exact Core
pin and append this plan, analytical tests and conceptual reuse. Replay the exact
predecessor and complete full owner verification and platform builds before
product adoption. This does not complete generated native controls, broader
segmentation parity, quantitative qualification or either legacy engine exit.


## Consolidation source-bound volume statistics

The full original M0-M9 milestone authorizes Medical statistics from a035a3a1accad9e1a9aa1f8a6d23f8399928dc50
on fully verified Core 5b1c03e9aeca4c775682db89983c5d44b5e58133. Replace only the duplicate numerical traversal
in MedicalVolumeSummary with Core delegation; retain scalar-component refusals
and make empty numerical inclusion an explicit refusal in that nonoptional API.
Add source-bound whole-volume and positive-segment statistics plans using the
interpreted source pipeline. Validate original source, requested value domain,
patient space and full convention. Preserve segment assessment independently of
selected/excluded/included numerical counts. Empty plans return absent statistics
with counts and declared domain; never infer HU/SUV or whole-organ coverage.

Core owns all sampling and moment arithmetic. Population standard deviation is
not measurement uncertainty. Hosts own work budgets, async lifetime, cancellation
and publication. No display mapping, parser, renderer or voxel loop moves here.
Preserve other sources/tests, presets, historical governance and checkers. Align
only the exact Core pin, append conceptual reuse, replay the exact predecessor,
and run full owner verification plus all four platform builds before adoption.
Broader ROI features, product integration, quantitative gates and both legacy
engine exits remain in the original active milestone.


## Consolidation source-bound plane-region statistics

The original M0-M9 milestone authorizes Medical ROI planning from
2c1e583129915a550ceeb59ef66ff44fe02fc392 on fully verified Core
dd839a5277d25c7f3071f46f00076d6f0715266c. Bind each geometric region to original
source field/space/full convention or exact frame/geometry. Reformat statistics
require an explicit slice with zero slab thickness; native frame statistics use
original pixel centres, independent of viewport/display transformations. Keep
interpreted value domain, unavailable samples and reconstruction coverage explicit.
Core owns every sample traversal, boundary test, exclusion and moment calculation.

Medical converts full prescribed geometric area using actual metric spacing only.
This is not clipped, counted-pixel, assessed-anatomy or coverage-weighted area.
Missing spacing and unknown singleton extent refuse area without losing numerical
statistics. Preserve metric-calibration attribution and require explicit supplied
area uncertainty; never substitute population spread or display aspect.

Preserve all prior sources/tests, presets, graphs and historical records/checkers.
Align the exact Core pin, append conceptual reuse and independent geometry,
applicability, area/count, coverage, identity, budget and cancellation witnesses.
Replay the exact predecessor; full owner verification and four platform builds
precede downstream adoption. Native ROI tools, broader C34, real-input precision
investigation, full original acceptance and both legacy exits remain pending.


## Consolidation plane-coordinate precision Core alignment

The full original milestone authorizes dependency-only alignment from
740eaedd59c42498478d33f698eb48ded414b2a7 to fully verified Core 53ddb5576f9e41765b0760d169e04800150d330a.
Preserve every owner source, test, input profile, translation, medical convention
and other dependency pin. Compensated affine coordinates and GPU execution remain
Core-owned; no format or medical correction moves into another layer. Replay the
exact predecessor and complete full owner verification and all four platform
builds before product adoption. No input, clinical, performance or broader parity
claim follows from this alignment; original M0-M9 and both legacy exits remain.


## Consolidation versioned plane display palettes

The full original milestone authorizes Medical normalized display palettes from
765616494d234a590b58593dd5678c1a37bb4dc9, on fully verified Core 0c68749cb87a2d38447b9ab4fc39bbd1de024b91.
Hot Iron, Spectrum, Cool-Warm and Bone are versioned, attributed MIT display
responses to the complete normalized source presentation. They define colour
only, not a calibrated tissue band, window, opacity material or physical sampling
reference step. Their names do not establish diagnostic display calibration.

Medical owns immutable palette data, sRGB encoding meaning and source/frame/value
applicability. Core owns every mapping operation, pixel loop and renderer. Preserve
source LUTs, reader inversion and prior grayscale resolution. Preserve an existing
final scalar stage during window/inversion adjustment; refuse palette composition
when that slot is already occupied instead of overwriting the stage. No source
interpretation, UI state, resource owner or input-profile expansion belongs here.

Preserve all previous tests, presets, graph edges and historical records/checks.
Align only the exact verified Core pin, append conceptual reuse and analytical
colour, nonlinear-LUT, inversion, frame/value binding and refusal witnesses.
Replay the exact predecessor and complete full owner verification and four platform
builds before adoption. Product colour controls, persistence, visual qualification
and both legacy-engine exits remain part of the active milestone.


## Consolidation plane scalar precision Core alignment

The original M0-M9 milestone authorizes dependency-only alignment from 9e3ef38d61f8b78f5be25977a817140c5e9602e9
to fully verified Core 03a07f79787be70da9f01c5ba8363dbe60ab44df. Preserve all sources, tests, profiles,
medical/format meanings, historical records/checkers and other dependency pins.
Relative scalar interpolation, finite fallback, slab mean and large-window ratio
execution remain Core-owned. Replay the exact predecessor and complete full
owner verification and all platform builds before product adoption. This adds
no domain interpretation, rendering path, qualification or legacy-exit claim.


## Consolidation nearest plane precision Core alignment

The original M0-M9 milestone authorizes dependency-only alignment from 4e91e0f5e93ee4f600315c943b0d05c0c9e01ccc
to fully verified Core de0813bda9803b241c60f2d55ace15c879e12551. Retain all domain sources, tests, profiles,
historical records/checkers and other pins. Residual-aware nearest selection,
half-voxel support and parameter accounting remain Core-owned. Replay the exact
predecessor and complete full owner verification and all platform builds before
product adoption. This does not establish binary64, mask-coordinate or general
nearest parity, a new input profile, qualification or legacy-exit claim.


## Consolidation shared nearest geometry Core alignment

The original M0-M9 milestone authorizes dependency-only alignment from c2ed0bb52ca86da2a330ff072e7dc67a2f8b68c1
to fully verified Core 457b04e25e48a3ff60e0b126c59e1d517d4ebb01. Retain all domain sources, tests, profiles,
historical records/checkers and other pins. Shared Imaging nearest selection,
bounded GPU address parameters and resource accounting remain Core-owned. Replay the exact
predecessor and complete full owner verification and all platform builds before
product adoption. This does not establish exact transformed geometry, independent DICOM
reference agreement, performance, input-profile expansion or either legacy exit.


## Consolidation world-coordinate precision Core alignment

The original M0-M9 milestone authorizes dependency-only alignment from 8d3fd40fc34e66146cc66465c31c44aca7146b83
to fully verified Core fa54aea7111d8ef01a4e6da9521175bea2f9d0b5. Retain all domain sources, tests, profiles,
historical records/checkers and other pins. Local world-coordinate projection,
nearest address parameters and resource accounting remain Core-owned. Replay the exact
predecessor and complete full owner verification and all platform builds before
product adoption. This does not establish exact transformed geometry, independent DICOM
reference agreement, performance, input-profile expansion or either legacy exit.


## Consolidation exact world-nearest Core alignment

The original M0-M9 milestone authorizes dependency-only alignment from 498a38a0307ac98cb6f8b5e6fe1b3534f46eb885
to fully verified Core cd5b73296d84683c7311e6e5e3f6f3773adecdc6. Preserve domain sources, tests, input profiles,
historical records/checkers and other pins. Spatial owns exact boundary order over
represented world/source operands; Imaging owns nearest selection and Metal reuses
its geometry query. No medical or DICOM interpretation is introduced in Core.
Replay the exact predecessor and complete full owner verification and platform
builds from fresh build state before product adoption. This alignment does not
establish decimal DICOM geometry, private reference agreement, comprehensive
geometry admission, visual/performance qualification or either legacy exit.


## Consolidation source-bound ray profiles

The original full M0-M9 milestone authorizes Medical ray profiles from
e4f0545f38e7b50fc91d98d5bf75b1e35c93e0f6 over fully verified Core e9170901527a700464769102edfbd5e9b671217b.
Reuse MedicalReformatPlan for original-source, coordinate-space, convention,
grid, slab and interpreted value-pipeline applicability. Core owns all numerical
sampling and descriptive statistics. Preserve unavailable depth slots and partial
coverage; do not infer a quantitative unit or repeat calibration in Medical.

Provide source-bound discrete sampled extrema for maximum/minimum projections;
first increasing-depth sample wins ties. Average projection refuses a unique
extremum, and slice mode refuses the projection tool. Add only an internal
sampled-location bridge to existing image geometry; preserve prior public
navigation and source validation. Do not recenter the originating slab or claim
continuous extrema, uncertainty, visible VR surfaces or new input qualification.

Preflight result/work ceilings and check cancellation before publication. Keep
all prior sources outside the named additive geometry bridge, tests, dependency
graph and historical records/checkers. Record conceptual reuse and independent
synthetic domain, location, coverage, identity, budget and cancellation witnesses.
Replay the exact predecessor, use fresh build state and complete full owner
verification and all platforms before downstream adoption. Product ray controls,
CSV export, source lifetime/cancellation integration and legacy exits remain open.


## Consolidation oriented whole-volume projections

The original M0-M9 milestone authorizes this additive Medical successor from
c70938a8e89955b6e8edfc31e9a045911aaf68b4 over verified Core 74c800a78e4e480fd2ca12c3cb88df75e1553917.
Core owns checked rotation, voxel-support bounds and bounded raster counts.
Medical binds original source, full convention, coordinate space and interpreted
value pipeline. Explicit oriented projection slabs span physical voxel support;
preserve the prior full-depth reference contract's sample-centre interval.
Preserve both frame handednesses, require caller sampling/count limits, and refuse
over-budget geometry without coarsening. Reuse MedicalReformatPlan for numerical
execution; do not add renderers, sampling math, playback or source parsing.

Preserve all prior sources/tests and historical records/checkers. Replay the exact
predecessor; validate independent oblique/reflected support corners, calibration,
source binding and deterministic repeated plans. Complete full owner and platform
verification before downstream adoption. Native rotation/cine and all original
qualification and legacy exit gates remain pending.


## Consolidation source-bound centerlines and cross-sections

The original M0-M9 milestone authorizes Medical centerline contracts from
15ffb00bc59fcb9abc668725bc95e3507125d5bb over fully verified Core
04515193f34b9545e7bc395b2cdaca09bbfa5969. Admit original-source image locations
with full coordinate-space, convention and support validation. Core owns path
lengths, bounded stations, frame transport and all scalar sampling. Medical owns
centerline identity, millimetre meaning and cross-section/slab applicability.
Each section captures the explicitly supplied value pipeline through the existing
MedicalReformatPlan. Preserve missing samples, coverage and unknown units.

Add only two internal validation bridges to MedicalImageGeometry; preserve every
prior source body and test. Keep geometry distinct from tissue membership and
projected-depth localization. Retain explicit limits, roll and cancellation; add
no extractor, smoothing, renderer, sampler, source parser or product defaults.
Append conceptual reuse and independent source-binding, analytic scalar, oblique/
reflected geometry, slab, exclusion, budget, cancellation and identity witnesses.
Replay the exact predecessor, use fresh build state and complete owner, Release
and platform verification before downstream adoption. Shared per-row CPR execution,
native workflows, broader qualification and both legacy exits remain required.


## Consolidation source-bound CPR plans

The original full M0-M9 milestone authorizes Medical straightened and fixed-reference
stretched CPR from a6d37bb6a690fcab697a268ad2258121d4f160c2 over verified Core d25f09113a15c911ce4a3c1790d6f54dee0e281a.
Reuse source-bound centerline frames, Core transverse reference geometry, bounded
row sampling and the existing interpreted value pipeline. Medical chooses CPR
meaning, explicit roll and transverse slab depth. Keep actual per-row world maps
and original arc stations; never fabricate a planar original source or a constant
along-row distance. Preflight row/pixel limits and observe cancellation.

Preserve exclusions and partial coverage. Unique source localization requires zero
thickness; projected slabs need a separate depth witness. Product must bind the plan
to its actual displayed frame. No local sampler, renderer, storage, DICOM parsing
or workflow belongs here. Retain prior sources/tests and historical governance,
append conceptual reuse and independent source/geometry/calibration/coverage/limit
and repeat witnesses, replay the exact predecessor and complete fresh owner, Release
and platform verification before product adoption. All native CPR workflows and
original qualification/legacy-exit gates remain required.


## Consolidation CPR presentation and categorical raster planning

The original full M0–M9 milestone authorizes Medical presentation and segmentation
extensions from 0d8c46d55866335172d1018417082e21e3bfff4f on unchanged verified Core
d25f09113a15c911ce4a3c1790d6f54dee0e281a. Share existing presentation applicability over
Core's general sampling request, binding the actual CPR plan, source and interpreted
value pipeline. Retain integral-only reconstruction refusals, source lookup, final
inversion and palette order. Do not resolve a fabricated planar proxy.

One categorical raster planner validates original source, coordinate space and the
complete convention, reuses prepared masks, and keeps reference surface / any / all
slab projection independent of intensity reduction. Preserve planar content identities
and source compatibility through aliases. No sampler, renderer, parser, selection
state or storage owner moves into Medical. Preserve all existing tests and sources
outside MedicalPlanePresentation.swift and MedicalSegmentationPlanePlan.swift, retain
the graph and historical records/checkers, append conceptual reuse and replay the exact
predecessor. Complete fresh owner, Release and platform verification before product
adoption. Native CPR workflows, original qualification and both legacy exits remain.


## Consolidation exact centerline station counts

The original full milestone authorizes Medical exact-count frames from 108b52d88afca31098f2153b7eb31fc8b768d84c
over verified Core 76330d1f3d77d0b79fe76bc23e0dc90d50dd794a. Delegate explicit endpoint-inclusive count
and transport to Core while preserving source, coordinate space, full convention
and existing frame identity encoding. Preserve the maximum-spacing API and every
other Medical implementation and test. Add independent calibrated CPR, reflected
geometry, count/identity/source/refusal and cancellation witnesses. No renderer,
sampler, input parser, viewport policy or active state belongs here. Keep an exact
Core-only graph, append reuse provenance and replay the exact predecessor. Fresh
full owner, Release and platform verification precedes downstream adoption; native
CPR workflows and all original qualification and legacy exits remain required.


## Consolidation authored and derived centerlines

The original full M0-M9 milestone authorizes Medical derivation contracts from
e3db543d64f1ce6bea8092e55ba6cffb6fba7e39 over fully verified Core 5138661cef56e07c3a7fc85dc3796c3178a2719a.
Keep authored and smoothed centerlines distinct. Validate field, coordinate space
and full convention before asking Core to cut corners, then admit derived points
through existing Medical source geometry. Reuse the existing centerline identity
and frame APIs; zero passes retains the exact original centerline. A separate
derivation identity binds authored geometry, operation parameters and derived
geometry, excluding mere work ceilings. Derived arc distances never stand for
authored-path arc distances or tissue membership.

Core owns every numerical smoothing and length operation. Medical adds no renderer,
sampler, parsing, editing history, persistence or reviewer state. Preserve all
previous implementations, tests and historical records/checkers. Record conceptual
reuse, replay the exact predecessor, and complete fresh full owner, Release and
platform verification before downstream adoption. Native controls/suggestions,
all original qualification and both legacy exits remain required.


## Consolidation source-bound centerline extraction

The original full M0-M9 milestone authorizes Medical extraction from 0592f75c802ffb513c606cffd8f947c811d34487
over fully verified Core 9e4c2cf37ecb4dd88e1323a1eedf0d4ac0f4acf2. Medical authenticates the original source,
segment reference, full coordinate convention and assessed coverage, preserving
picked locations separately from exact Core-selected voxel centres. Require two
distinct selected seeds and complete assessment before distance execution; missing
background remains an explicit Core refusal. Do not infer a vessel wall, radius,
clinical accuracy, medical default, or source inclusion from geometry alone.

Delegate all nearest selection, distance, weighted graph search and physical path
length to Core. Admit the combined distance/path/conversion array payload before
execution, retain cancellation and source/segment/seed identities, and publish
source-bound centre locations and a MedicalCenterline without smoothing,
decimation or review acceptance. Product owns asynchronous reservation, joining,
stale suppression and the pending-review workflow. Preserve all prior Medical
sources/tests and the exact Core-only package graph except its verified revision.
Append provenance and independent applicability, geometry, bounds, identity and
cancellation witnesses; replay the exact predecessor and complete full owner,
Release and platform validation before adoption. Product extraction integration,
all original qualification and both legacy-engine exits remain required.


## Consolidation explicit authored-coordinate admission

The original full M0-M9 milestone authorizes an additive Medical geometry API
from 5183eb5218e58b06a4f8216f1013159dba944a66 over unchanged verified Core
9e4c2cf37ecb4dd88e1323a1eedf0d4ac0f4acf2. Admit ordered finite millimetre positions through
the existing original-source containment operation after checking the explicit
coordinate space and complete convention. Preserve empty drafts, repeated points
and sub-voxel locations; a complete path still uses existing Core path validation.
Point capacity precedes output allocation, and cancellation precedes publication.

This API supplies geometry only. Product owns original-object and patient/user
authentication, archive encoding, author/review history and restoration transactions.
Do not fabricate a plane to admit saved world coordinates, read scalar samples,
clamp positions, grant review authority or introduce persistence into Medical.
Preserve all prior sources/tests, historical checkers and the exact package graph.
Append reuse provenance and replay the exact predecessor; full owner, optimized
and platform verification must pass before downstream adoption. Full CPR save/
restore and all original qualification and legacy-engine exits remain required.


## Consolidation resident-presentation Core alignment

The original full M0-M9 milestone authorizes dependency-only alignment from
09764fbfe76b4c5f3ab9cda54e3c7d509df62c42 to fully verified Core a13a8acdc181f19e6759518dd0e97cf949cf2728.
Core owns generic non-reserving resident-frame preflight; product owns complete
history preparation, mask retention, authentication and atomic publication.
Preserve all Medical sources, tests, other dependencies and historical records
and checkers. Add no renderer or domain interpretation. Replay the exact
predecessor and complete fresh owner and platform validation before downstream
adoption. This establishes no complete checkpoint, new input coverage, clinical
qualification, release readiness or legacy-exit claim.


## Consolidation source-bound acquisition timing

The original full M0-M9 milestone authorizes additive Medical frame sequence and
playback timing contracts from 2ff33507a47393642fc1cc7cb865394f4adeba4a on fully
verified Core 42e3f2316f07a7f21def5f024cf25deb6da14f03. Medical binds fresh
original/frame identities, independently interpreted geometry/value evidence,
structural completeness and explicit source versus review timing. Core owns all
timeline mathematics. Ingress owns raw timing interpretation and original
membership; product owns playback tasks, source lifetime and protected saved
intent. Add no implicit review rate or persisted diagnostic eligibility.
Preserve all prior sources/tests/checkers and the package graph apart from the
exact Core pin. Append conceptual reuse without copying legacy code, replay the
exact predecessor and complete full owner verification before downstream adoption.
No full input, restart, performance, clinical, release or legacy-exit claim follows.


## Consolidation generic frame transport Core alignment

The original full M0-M9 milestone authorizes dependency-only alignment from
602c0ca3b983e27a4fb6a6d24eb724424595d11b to fully verified Core 01a795dfbf02be4a06d37931da6fe0789b36b1d2.
Core owns clock-free play, pause, seek and stepping over bounded frame timelines.
Medical retains source/review timing semantics; Adapter retains DICOM translation;
product owns clocks, tasks, presentation and protected stopped playback intent.
Preserve all existing sources, tests, package edges and historical records/checkers.
Replay the exact predecessor and complete fresh owner and four-platform validation
before downstream adoption. This grants no new input qualification, completed
viewer playback, restart, release or legacy-engine exit claim.


## Completed-path support-processing Core alignment

The owner's 2026-09-14 performance-first delivery authorizes dependency-only
alignment from 1559c2822693e7f32d5d696a6f177ed55bb2f53c to verified Core
be5f017fa788633012215eef0946969622b0f350. Preserve domain sources, tests, package edges,
historical records and checks. Replay the exact predecessor and verify owner
and platform builds before product adoption. This internal exact-connectivity
optimization adds no domain behavior or input coverage. Product owns real-input
performance measurement; no full milestone or release qualification is claimed.


## Completed-path parametric palette retirement

The owner's performance-first retirement scope authorizes an additive Medical
parametric display catalog from 40809182fe1d85669c7552383b8c6ded5d847965. Preserve
normalized anchor specification data and ordinal refusal behavior with independent
implementation and synthetic tests. Core owns interpolation and compositing;
product owns selection and scalar-range binding. Add no clinical qualification,
physical volume material, rendering implementation, or application default. Keep
the dependency graph and prior sources/tests unchanged, replay the predecessor,
and verify owner/platform builds before adoption and legacy deletion.


## Completed-path loading performance Core alignment

The owner's 2026-09-14 instruction to complete loading and interaction performance
authorizes dependency-only alignment from c6a94914918bfda6b222f5df81d24e0cd6759f56 to Core
9d13561bebb456fd1ac8a60dbc8aa3170b48d460. Preserve all domain sources, tests, other package
edges, historical checkers and records. Verify the exact predecessor, full owner
and platform builds before final product adoption. Core retains exact gradient
field bits while changing internal execution; no new domain behavior, input
coverage, clinical qualification or release claim follows.


## Contiguous scalar-loading Core alignment

The owner's 2026-09-15 loading-performance request supports dependency-only
alignment from 1af6b78a6eb164f6b412358efc6b7a432f7503da to Core
d180b72d588fa8344c9631a781da14e492d2041a. Preserve domain sources, tests, all other dependencies and historical
governance. Core changes only exact immutable scalar upload traversal. Verify
the predecessor, owner and platform builds before product adoption. No new
domain behavior, input coverage, clinical qualification or release is claimed.


## Segmentation completion camera dependency alignment

The owner's 2026-09-20 coordinated-owner authorization supports dependency-only
alignment from 1295cd6a57bd0c25b8119bc854568afcfd08e49c to fully verified Core
ec36da489b5b580cb7797fe521942cc2ca907612. Core owns simultaneous camera-basis rotation;
no camera math, input policy or rendering implementation moves into this owner.
Preserve all runtime sources, tests, other dependencies and historical governance.
Replay the exact predecessor and complete owner and platform verification before
app adoption. This is not new input coverage, clinical qualification or release.

## Segmentation completion source-bound membership editing

The owner's coordinated-repository authorization supports additive editing from
b26cbb4d37fa3b7c85817efcd56cbcbea39ccc13 on fully verified Core
0ec2fa544543463ee4ebc618226090dfb3b9a631. Medical binds immutable revisions to the
original source, coordinate convention, explicit assessment and predecessor
provenance. Core alone changes packed membership. Preserve assessment unless a
producer supplies an explicit replacement; never infer assessment from a positive
mask. Admit retained and peak additional packed payload before execution. The host
owns input storage, async admission/publication, brush gestures, author/reviewer
policy, history and persistence. Preserve previous runtime, tests, package edges
and evidence; append item-level reuse, successor checks and exact predecessor
replay. Full owner/platform verification precedes downstream adoption. No clinical,
performance, input-profile expansion or release qualification follows.

## Segmentation completion source-bound brush planning

The same coordinated-owner authorization extends the additive candidate from
1eb3da5978efd38e7f2c30917d888dbf21a74dd9 using fully verified Core
946899c9106545183c7494f56ff1a6af66574ffe. Medical validates single-slice source/plane
applicability, explicit millimetre radius/depth, bounded edit payload and unchanged
assessment. Core alone rasterizes the continuous stroke. The host owns gesture
lifetime, work admission, grouped drafts, publication, history and review.
Preserve all historical source/tests/checkers and other dependency edges. Append
conceptual reuse, synthetic numerical/refusal tests and successor verification
with exact-predecessor replay. Complete owner/platform verification before app
adoption. No new input profile, clinical, performance or release claim is made.

## Segmentation completion same-source plane copying

The user's explicit same-series slice-copy choice authorizes this additive
successor from 1a272ef3f0d08f18a084fde661945aa626b1e6a0, using Core
684875bd08ee6b43293428e710f3016eeb551a73. All six Core owner gates passed;
its original aggregate preserves the initial clone-nesting failure and the
repaired conformance evidence. Medical binds the original source, coordinates,
predecessor and attribution. Explicit copying replaces membership AND assessment
on selected index planes, keeping unknown distinct from excluded. This creates
derived coverage, never reviewer acceptance. Core alone copies packed bits.
Admit aggregate work, retained payload and peak new payload with subset scratch.
Hosts own target selection, transactions, history, persistence and review.
Preserve historical sources/tests/checkers and other dependency edges; append
conceptual reuse, independent synthetic tests and exact-predecessor verification.
Complete Medical owner/platform gates before downstream adoption. No broader SEG
profile, clinical, performance or release qualification follows.

## Segmentation completion explicit segment role

The full coordinated-owner goal authorizes an additive role contract from
a732195f406bffa995b3615679bcef64abf44ce9. Ingress may explicitly designate a
segment as background; never infer that designation from an identifier or mask.
Bind the role to content identity and preserve it through editing/plane copying.
Keep default region identities and existing source/coverage validation unchanged.
No parser, format tag, visibility policy or new Core algorithm belongs here.
Append reuse evidence and an exact-predecessor successor checker; finish all
owner/platform gates before publication or app adoption. This is not clinical
or complete segmentation qualification.

## Segmentation completion exact fractional semantics

The coordinated-owner full goal authorizes additive fractional semantics from
aadfaf3608e87e48192722362dae0e9391ce7c1a on the unchanged Core dependency.
Preserve exact numerator/maximum, probability versus occupancy, source/space/full
convention and independent assessment. Reuse Core sampling and bounded statistics
for validation; add no voxel loops, threshold defaults, parser, renderer or host
state. Preserve existing sources/tests/pins and historical evidence. Append reuse
and successor governance with exact-predecessor replay, and complete owner/platform
verification before publication or adoption. Value-aware display, analysis, edits,
export and product qualification remain required by the full goal.

## Segmentation completion continuous fractional overlay

The coordinated-owner goal permits an additive display-plan successor from
2b6f4fde57601d6335632f92182f1cf7b130615f. Medical binds selected identifiers,
source/space/full convention, probability versus occupancy, numerator maximum and
assessment legend. Delegate normalized numerator tint, exact sampling, composition
and resource ownership to Core's scalar overlay contract. Complete-source coverage
uses an explicit all-assessed assertion, never a generated threshold mask. Preserve
historical implementations/tests/checkers. Core pin adoption requires its complete
owner verification and publication; this draft may be prepared before adoption but
must not claim compilation or qualification against the old Core dependency.
Append reuse/successor checks and complete owner/platform gates before publication.

## Segmentation completion mixed categorical/fractional display

The coordinated-owner goal permits an additive successor from
f9c38f5cff8281bd271525fa7194c5d9e3abfeeb binding both representations to the same
original reference and explicit appearance order. Preserve separate binary
assessment and fractional meaning/maximum, reject identifier ambiguity and
implicit fractional visibility, and admit aggregate retained payload. Core owns
all sampling/composition and resource accounting. Reuse existing display plans;
add no voxel conversion, renderer, product state or fallback. Drafting against
the unpublished Core order contract creates no adoption or compilation claim.
Adopt only fully verified/published Core, then complete successor governance,
exact-predecessor replay and Medical owner/platform checks before publication.

## Segmentation completion fractional value editing

The coordinated-owner full goal permits an additive successor from
fc08e37674d1e81eb9dcb4e6fe7b30b6ee400db4. Preserve exact numerator/maximum,
probability versus occupancy, source/space/full convention and explicit assessment.
Every edited voxel must be assessed, including assigned zero; revised coverage
must be explicitly supplied. Delegate byte mutation and same-source value copying
to Core, retain ordered revision provenance and preflight simultaneous payload.
No voxel scan, binary threshold, parser, gesture or history owner belongs here.
Drafting against unpublished Core grants no compilation or adoption claim. Adopt
only verified/published Core; preserve history and append reuse, successor seals,
exact-predecessor replay and owner/platform checks before publication.

## Segmentation completion exact fractional brush

The coordinated-owner goal permits an additive successor from
312e8209c115848a2a81c291f2d1f03321b02811 on the unchanged verified Core pin.
Delegate geometric rasterization to Core's existing planar stroke. Medical binds
source, prescription, explicit depth and assessment to exact numerator intent;
zero must not expand assessment. Admit simultaneous coordinate/value intent arrays.
No fractional threshold, new voxel algorithm, UI gesture/history or storage mutation
belongs in this plan. Preserve historical sources/tests and append reuse, successor
seals, exact-predecessor replay and all owner/platform gates before publication/adoption.

## Native 2D continuous frame candidate (2026-09-25)

The user's native 2D tool-parity request authorizes preparation of a source-bound
continuous frame viewport/plan over the isolated Core continuous viewport candidate.
Start from b3412ab648650e35012f169029977ffc556c375a. Preserve existing frame behavior
and share MedicalPlanePresentation's applicability checks. Core owns every transform,
sampling and rendering operation. Keep scalar, metric and patient evidence distinct.
Full Core verification, exact dependency governance and Medical verification remain
required before downstream adoption. No product release or clinical claim is made.

## Native 2D multi-point measurement candidate

The same native tool-parity request authorizes source-bound open-polyline length
and acute, endpoint-order-independent Cobb angle contracts from verified local
candidate 4ec581b7c535edfa22b17035f02d8e142146619c. Reuse Core Polyline3D and vector
angles; Medical owns calibration, source applicability, units and explicit total
uncertainty. No image sampling, parser, renderer or app history belongs here.
Preserve prior behavior and add bounded successor governance, synthetic tests
and owner/platform verification before downstream dependency adoption.


## Native 2D specialty construction candidate

The existing native tool-parity authorization permits an additive successor from
e7d293efc0694e4fec3897f873a3be492db851e9 for Dynamic Angle, quadrilateral Axis Guide
and TA-GT perpendicular-arm readouts. Preserve the unchanged verified Core pin.
Delegate polygon validity, interpolation and plane projection to existing Core
APIs. Medical owns source/calibration applicability and the interpretation of the
four distances and acute/reflex values. Axis guides invent no scalar quantity;
derived off-image feet grant no sampling authority. Preserve predecessors and
complete successor, synthetic and owner/platform checks before downstream adoption.


## Native 2D source-bound object translation candidate

The existing native tool-parity request permits an additive successor from
7c6432af22f9be45b173c3bf70d5993e776f11fb on the unchanged verified Core pin.
Core owns displacement and point addition. Medical admits authored controls and
pointer anchors from one original frame and geometry, validates complete bounds
without clamping, and requires no metric evidence for graphical intent. Admit
point capacity and cancellation before publication. Preserve all prior sources,
tests and checkers; append reuse and exact-predecessor governance and complete
owner/platform gates before downstream adoption. Product retains gesture,
preview, transaction, history and persistence ownership. No release claim.


## Native 2D original-frame mask and contour editing

The native tool-parity request authorizes an additive successor from
d316da302f0f330e705279c9cd5fa9abf96b2492 using the independently verified Core
planar editing candidate. Medical binds exact frame/geometry, dimensions,
calibration, image bounds and closed topology. Core owns membership, arithmetic
and local deformation. Original-frame masks remain distinct from contours and
volume segmentation; missing metric evidence stays unavailable. Preserve all
prior sources, tests, graph edges and checkers apart from the exact Core pin.
Append reuse, successor and exact-predecessor checks; complete owner/platform
verification before app adoption. No clinical, release or full-workflow claim.


## Native 2D explicit total-distance uncertainty

The native tool-parity goal authorizes an additive distance overload from
5a198c3822eb42d2a7cfa526caeae26b23a73c75 on the unchanged verified Core pin.
Retain explicit total standard uncertainty for coincident as well as separated
endpoints, without inferring independent endpoint uncertainty or substituting a
polyline. Reuse the existing source/geometry/calibration-bound distance method.
Preserve all historical production APIs and tests except exact explicit `unsafe`
annotations in the two existing fractional cancellation test files required by
the current strict-memory-safety compiler. Seal those bounded repairs. Append
reuse and exact-predecessor governance and complete owner/platform gates before
downstream adoption. No parser, UI, persistence, release or clinical claim.

## Native 2D source-bound mask translation successor

The active native tool-parity request authorizes this additive successor from
fb00ae71836c7bd0ac8ecee0e9895b4f0e99771c, adopting verified Core
9338e19a675444c23a21c572905fcfa4d0ed5c43. Medical admits exact original-frame and
geometry authority around Core's bounded integral membership translation. Preserve
all existing sources, historical records and tests; change only the exact Core
pin in the dependency graph. Append reuse, successor checks and exact-predecessor
replay. Product owns gesture rounding, preview, transactions and persistence.
Complete owner and Apple platform gates before app adoption; no clinical or
release qualification is claimed.

## Native 2D source-bound rectangle query successor

The active tool-parity goal authorizes an additive successor from 4735dbb6746421639b4a3fdb411a81867967256c,
adopting verified Core c4c9080d3ca014ccf16d2c771fe1db0cd9d71515. Medical admits every source-bound path
location and exact mask/frame geometry before delegation to Core's bounded
rectangle query. No inference of metric evidence, parser, UI geometry math or
sampling authority. Preserve prior source/tests/governance; only exact Core pin
changes in the graph. Append reuse and exact-predecessor verification. Complete
owner/platform gates before app adoption; no release or clinical claim.

## Native 2D projected region successor

The active tool-parity goal authorizes this additive successor from 0a71693fd5c18884661e34f9bfc3f752df30400d
adopting verified Core c6b9ff9db8f22cc2840e3648f68bb24d133f6688. Medical binds existing plane regions to
exact original frame and geometry before generic primitive projection and query.
Core owns geometry; product owns gestures, UI placement and history. Preserve
prior sources/tests/governance; append reuse and exact-predecessor checks. Complete
owner and platform gates before app adoption. No clinical or release claim.

## macOS fractional source-sample presentation candidate (2026-10-02)

The user authorizes an additive successor from exact commit
f96ad68b57c4327f183da55f6738c058c684bba9 on the unchanged Core pin. Admit a distinct
source-sample input contract without asserting integral calibrated values. Retain
exact source/frame/value binding and refuse linear interpolation and multi-sample
means; inversion cannot relax applicability, while explicit window replacement
may. Core owns numerical mapping; the caller owns opt-in and selection. Preserve
historical authorities, append reuse and sealed exact-predecessor governance.
Current qualification scope is macOS only. Other-platform gates remain deferred,
not passed; no product adoption, publication or clinical qualification is claimed.


## Host presentation clock Core alignment (2026-10-05)

The user authorized the WW/WL scheduling repair and its required dependency
alignment. From 9703516553c4da0b6ed6fb41b6ccebe7fc43d776, change only the exact
Core pin to 1dd0bbe515ad9c3a2e00d0cab0121481cb385fe7. Preserve all Medical
production sources, tests, other dependency pins and historical governance.
Append a dependency-only successor and mutation checks, replay the exact
predecessor and complete owner verification before adoption. This grants no
new input profile, clinical qualification, product acceptance or release claim.


## Bounded actual-positive presentation Core alignment (2026-10-06)

The user owns Core, Medical and DICOM Adapter and authorizes the full native
viewer performance redesign and necessary dependency adoption. From 3fbb1fbadf423974a3d5779ec6c05c9a51678844,
change only the exact Core dependency to b4719c1d44e3586f7ed579cc32eda3937ae5b00f. Preserve all Medical
production sources, clinical/translation contracts, tests, input profiles, other
pins and historical governance. Core owns the opt-in bounded presentation
implementation; the default capacity remains one. Append the dependency-only
successor and mutation checks, replay the exact predecessor, and complete all
owner gates before downstream adoption. This grants no new input profile,
clinical qualification, product acceptance or release claim.

Before authorized publication, local verification may resolve that exact
verified Core commit through a temporary isolated SwiftPM mirror. Record this
local-only graph explicitly; it proves neither remote availability nor published
adoption. Final publication and original-origin graph binding remain separate
gates. Do not commit temporary mirror configuration or rewrite non-owner pins.
