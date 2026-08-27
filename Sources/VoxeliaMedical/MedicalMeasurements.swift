// SPDX-License-Identifier: MIT

import VoxeliaSpatial

public enum MedicalMeasurementUnit: String, CaseIterable, Hashable, Sendable {
  case millimeter
  case squareMillimeter
  case cubicMillimeter
  case degree
  case hounsfieldUnit
  case standardizedUptakeBodyWeight
  case unitless
}

public struct MedicalMeasurement: Hashable, Sendable {
  public let value: Double
  public let standardUncertainty: Double
  public let unit: MedicalMeasurementUnit

  public init(
    value: Double,
    standardUncertainty: Double,
    unit: MedicalMeasurementUnit
  ) throws {
    guard value.isFinite, standardUncertainty.isFinite else {
      throw MedicalContractError.nonFiniteMeasurement
    }
    guard standardUncertainty >= 0 else {
      throw MedicalContractError.negativeUncertainty
    }
    self.value = value == 0 ? 0 : value
    self.standardUncertainty = standardUncertainty == 0 ? 0 : standardUncertainty
    self.unit = unit
  }
}

public enum MedicalMeasurementAlgorithms {
  public static func distance(
    from start: FinitePoint3D,
    to end: FinitePoint3D,
    coordinateStandardUncertainty: Double = 0
  ) throws -> MedicalMeasurement {
    guard coordinateStandardUncertainty.isFinite else {
      throw MedicalContractError.nonFiniteMeasurement
    }
    guard coordinateStandardUncertainty >= 0 else {
      throw MedicalContractError.negativeUncertainty
    }
    let displacement = try start.displacement(to: end)
    return try MedicalMeasurement(
      value: displacement.magnitude(),
      standardUncertainty: (2 * coordinateStandardUncertainty * coordinateStandardUncertainty)
        .squareRoot(),
      unit: .millimeter
    )
  }
}
