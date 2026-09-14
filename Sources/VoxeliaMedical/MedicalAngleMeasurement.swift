// SPDX-License-Identifier: MIT

import VoxeliaSpatial

extension MedicalMeasurementAlgorithms {
  /// Unsigned angle at the vertex, reported in degrees. The caller supplies
  /// angular uncertainty explicitly; coordinate uncertainty is not converted
  /// through an assumed propagation model. Degenerate arms refuse in Core.
  public static func angle(from start: FinitePoint3D, at vertex: FinitePoint3D,
    to end: FinitePoint3D, standardUncertaintyDegrees: Double) throws -> MedicalMeasurement {
    let first = try vertex.displacement(to: start)
    let second = try vertex.displacement(to: end)
    let radians = try first.angleRadians(to: second)
    return try MedicalMeasurement(value: radians * (180 / Double.pi),
      standardUncertainty: standardUncertaintyDegrees, unit: .degree)
  }
}
