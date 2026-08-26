# VoxeliaMedical architecture

## PH-00 state

PH-00 establishes ownership and an intentionally capability-free package. It
does not implement medical semantics. The entire production source tree is one
internal compile marker that proves the accepted licence marker and fail-closed
architecture/OS conditions compile.

```text
VoxeliaMedicalTests --> VoxeliaMedical --> VoxeliaCore::VoxeliaCore
```

The package publishes one library product and contains one production target
plus one test target. The library has no public declaration in PH-00. The Core
edge is an exact revision requirement during development and becomes an exact
semantic-version requirement only in the separately reviewed promotion
manifest.

## Ownership boundary

VoxeliaMedical owns future reusable, application-neutral medical meaning over
published Core contracts. Authorised future subjects include medical
coordinate conventions, modality semantics, patient-free anatomy contracts,
measurements and uncertainty, registration specialisations, reusable findings
and carefully governed reusable presets.

PH-00 admits none of those capabilities. DICOM parsing and interpretation,
adapter bridges, renderer implementations, user interface, application policy,
workflow, persistence, PACS, product defaults, deployment policy and product
claims remain outside this repository. Fixture definitions, generators and
generated fixture assets belong to VoxeliaValidation; no production or test
target here may depend on Validation.

## Platform and memory-safety boundary

The package declares macOS 15, iOS 18, tvOS 18 and visionOS 2. Compile-time
guards reject non-ARM64 architectures and every other OS even when a build tool
attempts to bypass the manifest. Swift 6 language mode and SwiftPM 6.2 strict
memory-safety checking apply to both targets.

## Enforcement

`Scripts/medical_boundary.py` scans `Package.swift` and production sources for
prohibited imports and concepts and rejects any public, open or package-level
source declaration. `Scripts/check_conformance.py` validates the manifest,
governance records, compile marker, agent-instruction topology and dependency
allowlist. `make verify` runs the complete local gate and emits sanitised JSON
beneath `.build/ph00/`.
