// SPDX-License-Identifier: MIT
#if !arch(arm64)
  #error("VoxeliaMedical supports ARM64 only.")
#endif
#if !(os(macOS) || os(iOS) || os(tvOS) || os(visionOS))
  #error("VoxeliaMedical supports Apple operating systems only.")
#endif

import VoxeliaCore
import VoxeliaImaging

public enum MedicalPlaneStatisticsRefusal: String, CaseIterable, Error, Sendable {
  case sourceMismatch = "VOX-MED-PSTAT-001"
  case valueDomainMismatch = "VOX-MED-PSTAT-002"
  case projectedDepthUnsupported = "VOX-MED-PSTAT-003"
}

public enum MedicalPlaneRegionReference: Hashable, Sendable {
  case volume(MedicalSegmentationReference)
  case imageFrame(frameIdentity: VoxeliaDigest, geometryIdentity: VoxeliaDigest)

  func append(to encoder: inout CanonicalDigestEncoder) {
    switch self {
    case .volume(let reference):
      encoder.append(UInt8(0))
      reference.append(to: &encoder)
    case .imageFrame(let frame, let geometry):
      encoder.append(UInt8(1))
      encoder.append(frame)
      encoder.append(geometry)
    }
  }
}

/// A closed geometric region in a source-bound grid. Reformat regions use an
/// explicit Medical plane; image-frame regions use original source pixel centres,
/// independent of display fit, zoom, aspect and presentation. Holds no pixel data.
public struct MedicalPlaneRegion: Sendable {
  public let reference: MedicalPlaneRegionReference
  public let grid: ScalarSamplingGrid
  public let shape: PlanarSampleRegion
  public let contentIdentity: VoxeliaDigest
  private let metric: MedicalImagePixelSpacing?

  public init(source: MedicalReformatSource, prescription: MedicalPlanePrescription,
    shape: PlanarSampleRegion) throws {
    _ = try source.field.requireSourceVolume()
    guard source.coordinateSpaceIdentity == prescription.coordinateSpaceIdentity else {
      throw MedicalReformatRefusal.coordinateSpaceMismatch
    }
    guard source.convention == prescription.convention else {
      throw MedicalReformatRefusal.coordinateConventionMismatch
    }
    try self.init(reference: .volume(.init(source: source)), grid: prescription.grid, shape: shape,
      metric: try .init(rowMillimetres: prescription.grid.rowSpacing,
        columnMillimetres: prescription.grid.columnSpacing, calibration: .sourceDeclared))
  }

  public init(source: MedicalImageFrameSource, shape: PlanarSampleRegion) throws {
    _ = try source.frame.plane.field.requireSourceVolume()
    try self.init(reference: .imageFrame(frameIdentity: source.frame.contentIdentity,
      geometryIdentity: source.geometry.contentIdentity), grid: source.nativeGrid,
      shape: shape, metric: source.geometry.pixelSpacing)
  }

  private init(reference: MedicalPlaneRegionReference, grid: ScalarSamplingGrid,
    shape: PlanarSampleRegion, metric: MedicalImagePixelSpacing?) throws {
    self.reference = reference
    self.grid = grid
    self.shape = shape
    self.metric = metric
    var encoder = CanonicalDigestEncoder(domain: try .init("voxelia.medical.plane-region.v1"))
    reference.append(to: &encoder)
    encoder.append(grid.contentIdentity)
    encoder.append(shape.contentIdentity)
    contentIdentity = encoder.finalize()
  }

  /// Full prescribed geometric area, including any part outside the grid/source.
  /// This is neither counted-pixel area, assessed anatomy nor coverage-weighted
  /// area. Explicit uncertainty is supplied independently of population spread.
  /// Missing metric spacing or a zero-spacing singleton dimension refuses.
  public func area(standardUncertaintySquareMM: Double) throws -> MedicalPlaneRegionArea {
    guard let metric else { throw MedicalImageFrameRefusal.metricGeometryUnavailable }
    guard metric.rowMillimetres > 0, metric.columnMillimetres > 0 else {
      throw MedicalImageFrameRefusal.singletonExtentUnknown
    }
    let measurement = try MedicalMeasurement(
      value: shape.areaInGridUnits * metric.columnMillimetres * metric.rowMillimetres,
      standardUncertainty: standardUncertaintySquareMM, unit: .squareMillimeter)
    return .init(regionIdentity: contentIdentity, measurement: measurement, calibration: metric.calibration)
  }
}

public struct MedicalPlaneRegionArea: Sendable {
  public let regionIdentity: VoxeliaDigest
  public let measurement: MedicalMeasurement
  public let calibration: MedicalImageSpacingCalibration
}
