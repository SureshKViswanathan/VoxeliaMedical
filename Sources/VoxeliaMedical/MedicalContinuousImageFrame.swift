// SPDX-License-Identifier: MIT

#if !arch(arm64)
  #error("VoxeliaMedical supports ARM64 only.")
#endif
#if !(os(macOS) || os(iOS) || os(tvOS) || os(visionOS))
  #error("VoxeliaMedical supports only macOS, iOS, tvOS and visionOS.")
#endif

import VoxeliaCore
import VoxeliaImaging
import VoxeliaSpatial

/// Source-bound continuous display mapping. The base supplies fit, quarter turn
/// and reflection; Core rotates about the output centre and then translates.
/// Display aspect never becomes evidence of metric or patient calibration.
public struct MedicalContinuousImageFrameViewport: Sendable {
  public let base: MedicalImageFrameViewport
  public let mapping: ScalarPlaneContinuousViewport
  public let sourceGeometry: MedicalImageFrameGeometry
  public let contentIdentity: VoxeliaDigest
  public var sourceFrameIdentity: VoxeliaDigest { base.sourceFrameIdentity }

  public init(source: MedicalImageFrameSource, base: MedicalImageFrameViewport,
    angleRadians: Double, translation: FinitePoint2D = .zero) throws {
    guard source.frame.contentIdentity == base.sourceFrameIdentity else {
      throw MedicalImageFrameRefusal.sourceMismatch
    }
    self.base = base
    sourceGeometry = source.geometry
    mapping = try .init(base: base.geometry, angleRadians: angleRadians, translation: translation)
    if angleRadians == 0, translation == .zero {
      contentIdentity = base.contentIdentity
    } else {
      var encoder = CanonicalDigestEncoder(domain: try .init("voxelia.medical.continuous-frame-viewport.v1"))
      encoder.append(base.contentIdentity)
      encoder.append(sourceGeometry.contentIdentity)
      encoder.append(mapping.contentIdentity)
      contentIdentity = encoder.finalize()
    }
  }

  public func location(at viewportPixel: FinitePoint2D) throws -> MedicalImageFrameLocation {
    guard viewportPixel.x >= -0.5, viewportPixel.x < Double(base.geometry.grid.columns) - 0.5,
      viewportPixel.y >= -0.5, viewportPixel.y < Double(base.geometry.grid.rows) - 0.5 else {
      throw MedicalImageFrameRefusal.outsideImage
    }
    return try sourceGeometry.location(at: mapping.referencePosition(at: viewportPixel))
  }

  public func project(_ location: MedicalImageFrameLocation) throws -> FinitePoint2D {
    guard try sourceGeometry.location(at: location.pixel) == location else {
      throw MedicalImageFrameRefusal.sourceMismatch
    }
    return try mapping.viewportPosition(for: location.pixel)
  }

  /// Oblique screen directions require physical spacing as well as patient
  /// axes. A display-only aspect ratio cannot supply missing anatomical scale.
  public func edgeLabels() throws -> MedicalImageFrameEdgeLabels? {
    if mapping.angleRadians == 0 { return try sourceGeometry.edgeLabels(in: base) }
    guard let patient = sourceGeometry.patientPlane, let spacing = sourceGeometry.pixelSpacing,
      spacing.columnMillimetres > 0, spacing.rowMillimetres > 0 else { return nil }
    let centre = try FinitePoint2D(x: Double(base.geometry.grid.columns - 1) / 2,
      y: Double(base.geometry.grid.rows - 1) / 2)
    let origin = try mapping.referencePosition(at: centre)
    func label(at point: FinitePoint2D) throws -> MedicalDirectionLabel {
      let reference = try mapping.referencePosition(at: point)
      let column = try patient.frame.xAxis.vector.scaled(by:
        (reference.x - origin.x) * spacing.columnMillimetres)
      let row = try patient.frame.yAxis.vector.scaled(by:
        (reference.y - origin.y) * spacing.rowMillimetres)
      let direction = try FiniteVector3D(x: column.x + row.x, y: column.y + row.y,
        z: column.z + row.z).normalized()
      return MedicalOrientationAlgorithms.label(for: direction, convention: patient.convention)
    }
    return try .init(right: label(at: .init(x: centre.x + 1, y: centre.y)),
      bottom: label(at: .init(x: centre.x, y: centre.y + 1)))
  }
}

/// An explicit raster request on the same original scalar frame and value
/// pipeline. No orthogonal planar proxy is fabricated for a rotated aspect map.
public struct MedicalContinuousImageFramePlan: Sendable {
  public let viewport: MedicalContinuousImageFrameViewport
  public let request: ScalarSamplingRequest
  public let outputValueDomain: ScalarValueDomainDescriptor
  public let sourceFrameIdentity: VoxeliaDigest
  public let contentIdentity: VoxeliaDigest

  public init(source: MedicalImageFrameSource, viewport: MedicalContinuousImageFrameViewport,
    interpolation: ScalarInterpolation, maximumRowCount: Int) throws {
    guard source.frame.contentIdentity == viewport.sourceFrameIdentity,
      source.geometry.contentIdentity == viewport.sourceGeometry.contentIdentity else {
      throw MedicalImageFrameRefusal.sourceMismatch
    }
    do { _ = try source.frame.plane.field.requireSourceVolume() }
    catch { throw MedicalImageFrameRefusal.originalSourceRequired }
    self.viewport = viewport
    sourceFrameIdentity = source.frame.contentIdentity
    outputValueDomain = source.valuePipeline.outputDomain
    let geometry = try viewport.mapping.samplingGeometry(maximumRowCount: maximumRowCount)
    if viewport.mapping.angleRadians == 0, viewport.mapping.translation == .zero {
      let legacy = try MedicalImageFramePlan(source: source, viewport: viewport.base, interpolation: interpolation)
      request = legacy.request.samplingRequest
      contentIdentity = legacy.contentIdentity
    } else {
      request = try .init(field: source.frame.plane.field, geometry: geometry,
        depth: .init(firstOffset: 0, lastOffset: 0, sampleCount: 1), interpolation: interpolation,
        values: .pipeline(source.valuePipeline), reduction: .mean)
      var encoder = CanonicalDigestEncoder(domain: try .init("voxelia.medical.continuous-frame-plan.v1"))
      encoder.append(sourceFrameIdentity)
      encoder.append(viewport.contentIdentity)
      encoder.append(request.contentIdentity)
      contentIdentity = encoder.finalize()
    }
  }
}
