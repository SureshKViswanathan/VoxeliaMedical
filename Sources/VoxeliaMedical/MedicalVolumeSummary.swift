// SPDX-License-Identifier: MIT

import VoxeliaImaging

public struct MedicalVolumeSummary: Hashable, Sendable {
  public let sampleCount: Int
  public let minimum: Double
  public let maximum: Double
  public let mean: Double
  public let populationStandardDeviation: Double
}

public enum MedicalVolumeAlgorithms {
  public static func summarize(
    _ volume: NativeScalarVolume,
    component: Int = 0
  ) throws -> MedicalVolumeSummary {
    guard volume.layout.components.indices.contains(component) else {
      throw MedicalContractError.scalarComponentRequired
    }
    guard volume.layout.components[component].interpretation == .scalar else {
      throw MedicalContractError.scalarComponentRequired
    }
    let dimensions = volume.layout.dimensions
    var count = 0
    var minimum = Double.infinity
    var maximum = -Double.infinity
    var mean = 0.0
    var sumOfSquaredDifferences = 0.0

    for z in 0..<dimensions.z {
      for y in 0..<dimensions.y {
        for x in 0..<dimensions.x {
          let value = try volume.calibratedValue(
            x: x,
            y: y,
            z: z,
            component: component
          )
          count += 1
          minimum = Swift.min(minimum, value)
          maximum = Swift.max(maximum, value)
          let delta = value - mean
          mean += delta / Double(count)
          sumOfSquaredDifferences += delta * (value - mean)
        }
      }
    }

    return MedicalVolumeSummary(
      sampleCount: count,
      minimum: minimum,
      maximum: maximum,
      mean: mean,
      populationStandardDeviation: (sumOfSquaredDifferences / Double(count)).squareRoot()
    )
  }
}
