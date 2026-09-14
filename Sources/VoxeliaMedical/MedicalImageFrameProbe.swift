// SPDX-License-Identifier: MIT

import VoxeliaCore
import VoxeliaImaging
import VoxeliaSpatial

public enum MedicalImageFrameProbeUnit: String, Hashable, Sendable {
  case hounsfieldUnit
  case unspecified
  case unrecognized
}

public enum MedicalImageFrameProbeRefusal: Error, Sendable {
  case resultMismatch
  case invalidStoredValue
}

/// An explicitly nearest-source-pixel query at a source-bound continuous
/// location. Core chooses the sample using its pixel-centre convention and
/// executes both requests; Medical neither samples nor applies calibration.
public struct MedicalImageFrameProbePlan: Sendable {
  public let location: MedicalImageFrameLocation
  public let storedRequest: ScalarGridSamplingRequest
  public let calibratedRequest: ScalarGridSamplingRequest
  public let outputValueDomain: ScalarValueDomainDescriptor
  public let contentIdentity: VoxeliaDigest

  public init(source: MedicalImageFrameSource, location: MedicalImageFrameLocation) throws {
    guard try source.geometry.location(at: location.pixel) == location else {
      throw MedicalImageFrameRefusal.sourceMismatch
    }
    _ = try source.frame.plane.field.requireSourceVolume()
    let reference = source.nativeGrid
    let origin = try ScalarPlaneProjection(grid: reference).worldPosition(at: location.pixel)
    let grid = try ScalarSamplingGrid(frame: .init(origin: origin,
      xAxis: reference.frame.xAxis, yAxis: reference.frame.yAxis, zAxis: reference.frame.zAxis),
      columns: 1, rows: 1, columnSpacing: reference.columnSpacing, rowSpacing: reference.rowSpacing)
    let depth = try ScalarSamplingDepth(firstOffset: 0, lastOffset: 0, sampleCount: 1)
    storedRequest = try ScalarGridSamplingRequest(field: source.frame.plane.field,
      grid: grid, depth: depth, interpolation: .nearest, values: .stored, reduction: .mean)
    calibratedRequest = try ScalarGridSamplingRequest(field: source.frame.plane.field,
      grid: grid, depth: depth, interpolation: .nearest, values: .pipeline(source.valuePipeline), reduction: .mean)
    self.location = location
    outputValueDomain = source.valuePipeline.outputDomain
    var encoder = CanonicalDigestEncoder(domain: try VoxeliaDigestDomain("voxelia.medical.image-frame-probe.v1"))
    encoder.append(location.sourceFrameIdentity)
    encoder.append(location.geometryIdentity)
    try encoder.append(location.pixel.x)
    try encoder.append(location.pixel.y)
    encoder.append(storedRequest.contentIdentity)
    encoder.append(calibratedRequest.contentIdentity)
    contentIdentity = encoder.finalize()
  }

  /// Bind completed numerical outputs to this exact source/location/plan.
  /// Excluded samples stay absent; neither output is replaced with zero.
  public func reading(stored: ScalarGridSamplingResult, calibrated: ScalarGridSamplingResult) throws
    -> MedicalImageFrameProbeReading {
    guard stored.requestIdentity == storedRequest.contentIdentity,
      calibrated.requestIdentity == calibratedRequest.contentIdentity,
      stored.sourceFieldIdentity == storedRequest.field.fieldIdentity,
      calibrated.sourceFieldIdentity == calibratedRequest.field.fieldIdentity,
      stored.grid == storedRequest.grid, calibrated.grid == calibratedRequest.grid,
      stored.samples.count == 1, calibrated.samples.count == 1 else {
      throw MedicalImageFrameProbeRefusal.resultMismatch
    }
    let raw = stored.samples[0]
    let value: Int64?
    if let raw {
      guard let exact = Int64(exactly: raw.value) else { throw MedicalImageFrameProbeRefusal.invalidStoredValue }
      value = exact
    } else { value = nil }
    let unit: MedicalImageFrameProbeUnit
    if try outputValueDomain.identity == MedicalScalarValueIdentityLibrary.computedTomographyHounsfieldDomain,
      try outputValueDomain.unit == MedicalScalarValueIdentityLibrary.hounsfieldUnit {
      unit = .hounsfieldUnit
    } else { unit = outputValueDomain.unit == nil ? .unspecified : .unrecognized }
    return MedicalImageFrameProbeReading(location: location, storedValue: value,
      calibratedValue: calibrated.samples[0]?.value, unit: unit, outputValueDomain: outputValueDomain,
      planIdentity: contentIdentity)
  }
}

public struct MedicalImageFrameProbeReading: Sendable {
  public let location: MedicalImageFrameLocation
  public let storedValue: Int64?
  public let calibratedValue: Double?
  public let unit: MedicalImageFrameProbeUnit
  public let outputValueDomain: ScalarValueDomainDescriptor
  public let planIdentity: VoxeliaDigest
}
