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

public enum MedicalImageFrameRefusal: String, CaseIterable, Error, Sendable {
  case originalSourceRequired = "VOX-MED-IMG-001"
  case sourceMismatch = "VOX-MED-IMG-002"
  case invalidDisplayAspect = "VOX-MED-IMG-003"
  case invalidPixelSpacing = "VOX-MED-IMG-004"
  case metricGeometryUnavailable = "VOX-MED-IMG-005"
  case patientGeometryUnavailable = "VOX-MED-IMG-006"
  case outsideImage = "VOX-MED-IMG-007"
  case singletonExtentUnknown = "VOX-MED-IMG-008"
}

/// Original single-plane samples with independently interpreted value and
/// geometric evidence. A frame needs neither patient coordinates nor physical
/// spacing to display. The host explicitly supplies the dimensionless displayed
/// pixel height/width; that ratio never becomes measurement spacing.
public struct MedicalImageFrameSource: Sendable {
  public let frame: ScalarImageFrame
  public let valuePipeline: ScalarValuePipeline
  public let nativeGrid: ScalarSamplingGrid
  public let geometry: MedicalImageFrameGeometry
  public let displayPixelAspectRatio: Double

  public init(
    frame: ScalarImageFrame, valuePipeline: ScalarValuePipeline,
    displayPixelAspectRatio: Double,
    pixelSpacing: MedicalImagePixelSpacing? = nil,
    patientPlane: MedicalPatientImagePlane? = nil,
    coordinateSpaceIdentity: VoxeliaOpaqueIdentity? = nil
  ) throws {
    do { _ = try frame.plane.field.requireSourceVolume() }
    catch { throw MedicalImageFrameRefusal.originalSourceRequired }
    guard displayPixelAspectRatio.isFinite, displayPixelAspectRatio > 0,
      (1 / displayPixelAspectRatio).isFinite
    else { throw MedicalImageFrameRefusal.invalidDisplayAspect }
    let grid = try frame.plane.samplingGrid()
    self.frame = frame
    self.valuePipeline = valuePipeline
    self.displayPixelAspectRatio = displayPixelAspectRatio
    nativeGrid = grid
    geometry = try MedicalImageFrameGeometry(
      frameIdentity: frame.contentIdentity, grid: grid, pixelSpacing: pixelSpacing,
      patientPlane: patientPlane, coordinateSpaceIdentity: coordinateSpaceIdentity)
  }
}

/// One image's source-bound viewport. Core owns fit, aspect, transforms and
/// sampling/pointer agreement. No patient convention is fabricated for display.
public struct MedicalImageFrameViewport: Hashable, Sendable {
  public let sourceFrameIdentity: VoxeliaDigest
  public let geometry: ScalarPlaneViewport
  public let contentIdentity: VoxeliaDigest

  public init(
    source: MedicalImageFrameSource, columns: Int, rows: Int,
    magnification: Double = 1, translation: FinitePoint2D = .zero,
    quarterTurn: ScalarPlaneQuarterTurn = .zero,
    reflectColumns: Bool = false, reflectRows: Bool = false
  ) throws {
    sourceFrameIdentity = source.frame.contentIdentity
    geometry = try ScalarPlaneViewport(referenceGrid: source.nativeGrid,
      columns: columns, rows: rows, magnification: magnification, translation: translation,
      quarterTurn: quarterTurn, reflectColumns: reflectColumns, reflectRows: reflectRows,
      displayPixelAspectRatio: source.displayPixelAspectRatio)
    var encoder = CanonicalDigestEncoder(
      domain: try VoxeliaDigestDomain("voxelia.medical.image-frame-viewport.v1"))
    encoder.append(sourceFrameIdentity)
    encoder.append(geometry.contentIdentity)
    contentIdentity = encoder.finalize()
  }
}

/// A calibrated frame compiled into the same Core numerical request as MPR.
/// This is exactly one source plane: no slab, volume admission or anatomical
/// axis is implied. Core owns execution, work limits, storage and presentation.
public struct MedicalImageFramePlan: Sendable {
  public let viewport: MedicalImageFrameViewport
  public let request: ScalarGridSamplingRequest
  public let outputValueDomain: ScalarValueDomainDescriptor
  public let sourceFrameIdentity: VoxeliaDigest
  public let contentIdentity: VoxeliaDigest

  public init(
    source: MedicalImageFrameSource, viewport: MedicalImageFrameViewport,
    interpolation: ScalarInterpolation
  ) throws {
    guard source.frame.contentIdentity == viewport.sourceFrameIdentity else {
      throw MedicalImageFrameRefusal.sourceMismatch
    }
    do { _ = try source.frame.plane.field.requireSourceVolume() }
    catch { throw MedicalImageFrameRefusal.originalSourceRequired }
    self.viewport = viewport
    sourceFrameIdentity = source.frame.contentIdentity
    request = try ScalarGridSamplingRequest(field: source.frame.plane.field,
      grid: viewport.geometry.grid,
      depth: ScalarSamplingDepth(firstOffset: 0, lastOffset: 0, sampleCount: 1),
      interpolation: interpolation, values: .pipeline(source.valuePipeline), reduction: .mean)
    outputValueDomain = source.valuePipeline.outputDomain
    var encoder = CanonicalDigestEncoder(
      domain: try VoxeliaDigestDomain("voxelia.medical.image-frame-plan.v1"))
    encoder.append(sourceFrameIdentity)
    encoder.append(viewport.contentIdentity)
    encoder.append(request.contentIdentity)
    contentIdentity = encoder.finalize()
  }
}
