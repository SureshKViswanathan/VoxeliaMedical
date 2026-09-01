# ADR 0009: WLVOI Medical presentation ownership

## Status

Candidate successor; not a release or clinical-use decision.

## Controlled input

WLVOI-04 is governed by `WLVOI-2026-09-01-ownership-001` and the adopted
architecture SHA-256
`643ae389ea0541b12cf5a6eadea58b233fe7d8e6bf47ccfd051a511cc1df7511`.
The immutable Medical entry is commit
`58d0809bb12d5120b9fbc8eb4684bf5a5f22628a`, tree
`166a903ac3fa6784e3e50e6aa867d6703ae933dd`. The exact Core dependency is
commit `1caeaef93dc637aa6727004b1c67df9da9661ddb`, tree
`25e0e1aa422d680ef2148b99154bcd3f242ab3de`.

## Decision

VoxeliaMedical publishes separate, immutable definitions for:

- medically named scalar display mappings;
- optional 3D RGBA and opacity materials;
- combined Medical presentation candidates that resolve into generic Core
  `ScalarPresentationMapping` values only after compatibility succeeds.

The first controlled registry contains exactly Lung, Soft Tissue and Bone at
definition version 1.0.0. Bone retains centre 400 and width 1800. All three
legacy material transfer functions remain byte-for-byte equal at their
reference windows. `MedicalRenderingPreset` remains available as an explicitly
documented material-only compatibility facade. `MedicalBoneWindowLevel`
retains its call surface and guidance ranges but now exposes separate Core
display and combined presentation mappings.

Compatibility compares the governed calibrated value-domain and unit identities
and independently assesses calibration availability. Source-specific
provenance is retained but excluded from domain equality. The five result
states are `compatible`, `compatibleWithConstraints`,
`unsupportedValueDomain`, `insufficientMetadata` and
`unavailableCalibration`, each with deterministic ordered reasons.

## Shared identity contract

Cross-repository producers reproduce the same opaque Core identities from
these exact UTF-8 seeds:

| Meaning | Opaque identity domain | Canonical payload seed |
|---|---|---|
| CT Hounsfield calibrated domain | `voxelia.scalar-domain.standard.v1` | `voxelia.standard.scalar-domain.ct-hounsfield.v1` |
| Hounsfield unit | `voxelia.scalar-unit.standard.v1` | `voxelia.standard.scalar-unit.ucum-hounsfield.v1` |

The final cross-ring Validation package must prove the Adapter-produced
descriptor and Medical requirement compare equal without importing Medical
into the Adapter.

## Historical checker qualification

The entry commit and tree are preserved exactly, including the entry
conformance checker at SHA-256
`6ec163efad3d4537d0db4e6c0a704aceae2e105906abb4f51a3cebc68d6d40f5`.
Running that checker at the entry commit produces one inherited governance
finding, `CONF-MED-D92-DECISION`: D93 Core constants are compared against the
immutable D92 compatibility ADR. This successor does not claim that entry
checker passed and does not rewrite it.

Historical closure instead replays the last internally consistent sealed D92
state at commit `3764790c05121c9a40138cd5e637f1b9eb6bb449`, tree
`80857e387d8e34b5e4806beeb7739e37eb27fd7a`, using its exact checker SHA-256
`7252a658ec18e3e5c348fb6d2cc1c3218fb846bf5a3fc2115eb510f25b072294`
in a disposable no-local checkout. The successor additionally verifies the
entry checker remains byte-identical.

## Consequences

Medical does not parse source attributes, own active application state,
implement rendering, clamp Core windows, mutate source pixels or choose a
display candidate. The application selects a compatible candidate and Core
owns target-scoped state and exact mapping mathematics. Historical PH-10
through D93 bytes remain unchanged; the qualified D92 checker is replayed
without rewriting either it or the inherited entry checker.
