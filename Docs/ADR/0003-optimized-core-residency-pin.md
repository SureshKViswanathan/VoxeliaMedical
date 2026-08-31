# ADR 0003: Optimized Core residency dependency pin

## Status

Accepted as an engineering dependency-compatibility increment.

## Decision

VoxeliaMedical exact-pins VoxeliaCore commit
`f55edafcd2fced8b5132c1717597e71abf3da010`. That Core commit preserves the
public contracts consumed by this package while removing the whole-volume
calibrated `Float` staging allocation from Metal residency publication.

This update changes no VoxeliaMedical API, algorithm, preset, refusal, medical
meaning, renderer boundary, product policy or qualification claim. The package
must resolve, compile and pass its complete synthetic test and conformance
suite against the exact new Core revision before promotion.

No performance, clinical, patient-use, tag or release claim follows from the
dependency update.
