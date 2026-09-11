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
  /// Descriptive calibrated values only; no medical unit or uncertainty is inferred.
  /// Source-excluded samples are omitted. An entirely excluded source refuses;
  /// source-bound analysis with explicit counts uses MedicalVolumeStatisticsPlan.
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
    let request = try ScalarVolumeStatisticsRequest(field: .init(sourceVolume: volume),
      component: component, values: .calibrated)
    let result = try ScalarVolumeStatistics.execute(request,
      budget: .init(maximumVoxelCount: volume.geometry.dimensions.voxelCount))
    guard let statistics = result.statistics else { throw MedicalVolumeStatisticsRefusal.emptyPopulation }
    return MedicalVolumeSummary(sampleCount: statistics.sampleCount,
      minimum: statistics.minimum, maximum: statistics.maximum, mean: statistics.mean,
      populationStandardDeviation: statistics.populationStandardDeviation)
  }
}
