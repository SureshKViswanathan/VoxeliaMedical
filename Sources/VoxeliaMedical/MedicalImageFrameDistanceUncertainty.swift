// SPDX-License-Identifier: MIT

extension MedicalImageFrameGeometry {
  /// Calibrated length with explicitly supplied total standard uncertainty.
  /// No endpoint independence or coordinate-uncertainty model is inferred.
  /// Coincident endpoints retain zero length and the supplied uncertainty.
  public func distance(from start: MedicalImageFrameLocation, to end: MedicalImageFrameLocation,
    standardUncertaintyMM: Double) throws -> MedicalImagePlaneMeasurement {
    try Task.checkCancellation()
    // Reuse the existing source/geometry/bounds/calibration checks and Core
    // distance construction. Only uncertainty semantics differ in this overload.
    let evaluated = try distance(from: start, to: end, coordinateStandardUncertaintyMM: 0)
    let measurement = try MedicalMeasurement(value: evaluated.measurement.value,
      standardUncertainty: standardUncertaintyMM, unit: evaluated.measurement.unit)
    try Task.checkCancellation()
    return MedicalImagePlaneMeasurement(measurement: measurement, calibration: evaluated.calibration,
      sourceFrameIdentity: evaluated.sourceFrameIdentity)
  }
}
