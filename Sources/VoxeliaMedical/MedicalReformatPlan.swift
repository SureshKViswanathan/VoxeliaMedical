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

public enum MedicalReformatRefusal: String, CaseIterable, Error, Sendable {
  case originalSourceRequired = "VOX-MED-RFM-001"
  case coordinateSpaceMismatch = "VOX-MED-RFM-002"
  case coordinateConventionMismatch = "VOX-MED-RFM-003"
  case invalidSlabPrescription = "VOX-MED-RFM-004"
  case depthSampleLimitExceeded = "VOX-MED-RFM-005"
}

/// Original, source-resolution scalar field plus already-interpreted spatial
/// and value meaning. The composition host is responsible for binding the
/// supplied space, convention and pipeline to this source. This type neither
/// infers calibration nor promotes relative values into a quantitative unit.
public struct MedicalReformatSource: Sendable {
  public let field: ScalarImageField
  public let coordinateSpaceIdentity: VoxeliaOpaqueIdentity
  public let convention: MedicalCoordinateConvention
  public let valuePipeline: ScalarValuePipeline

  public init(field: ScalarImageField, coordinateSpaceIdentity: VoxeliaOpaqueIdentity,
              convention: MedicalCoordinateConvention, valuePipeline: ScalarValuePipeline) throws {
    do { _ = try field.requireSourceVolume() }
    catch { throw MedicalReformatRefusal.originalSourceRequired }
    self.field = field
    self.coordinateSpaceIdentity = coordinateSpaceIdentity
    self.convention = convention
    self.valuePipeline = valuePipeline
  }
}

/// A plane with explicit spatial applicability. Arbitrary oblique frames use
/// the same contract as reference planes; edge labels describe the actual grid.
public struct MedicalPlanePrescription: Hashable, Sendable {
  public let grid: ScalarSamplingGrid
  public let coordinateSpaceIdentity: VoxeliaOpaqueIdentity
  public let convention: MedicalCoordinateConvention

  public init(grid: ScalarSamplingGrid, coordinateSpaceIdentity: VoxeliaOpaqueIdentity,
              convention: MedicalCoordinateConvention) {
    self.grid = grid
    self.coordinateSpaceIdentity = coordinateSpaceIdentity
    self.convention = convention
  }

  /// Radiological screen axes: axial L/P/S, coronal L/I/P, sagittal P/I/R
  /// for screen-right/screen-down/into-screen respectively. `firstCenter`
  /// explicitly locates the first output pixel; field-of-view fitting is separate.
  public static func radiological(_ orientation: MedicalReferenceOrientation,
      firstCenter: FinitePoint3D, columns: Int, rows: Int,
      columnSpacingMM: Double, rowSpacingMM: Double,
      coordinateSpaceIdentity: VoxeliaOpaqueIdentity,
      convention: MedicalCoordinateConvention) throws -> Self {
    let frame = try radiologicalFrame(orientation, origin: firstCenter, convention: convention)
    return try Self(grid: ScalarSamplingGrid(frame: frame, columns: columns, rows: rows,
        columnSpacing: columnSpacingMM, rowSpacing: rowSpacingMM),
        coordinateSpaceIdentity: coordinateSpaceIdentity, convention: convention)
  }

  /// The same radiological axes used by explicit planes, without selecting a
  /// field of view, sampling density, source or active position.
  public static func radiologicalFrame(_ orientation: MedicalReferenceOrientation,
      origin: FinitePoint3D, convention: MedicalCoordinateConvention) throws -> CartesianFrame3D {
    let horizontal: AnatomicalDirection
    let vertical: AnatomicalDirection
    let normal: AnatomicalDirection
    switch orientation {
    case .axial: (horizontal, vertical, normal) = (.left, .posterior, .superior)
    case .coronal: (horizontal, vertical, normal) = (.left, .inferior, .posterior)
    case .sagittal: (horizontal, vertical, normal) = (.posterior, .inferior, .right)
    }
    return try CartesianFrame3D(origin: origin,
        xAxis: vector(horizontal, convention: convention),
        yAxis: vector(vertical, convention: convention),
        zAxis: vector(normal, convention: convention))
  }

  public var rightEdge: MedicalDirectionLabel {
    MedicalOrientationAlgorithms.label(for: grid.frame.xAxis, convention: convention)
  }

  public var bottomEdge: MedicalDirectionLabel {
    MedicalOrientationAlgorithms.label(for: grid.frame.yAxis, convention: convention)
  }

  public var throughPlaneDirection: MedicalDirectionLabel {
    MedicalOrientationAlgorithms.label(for: grid.frame.zAxis, convention: convention)
  }

  private static func vector(_ direction: AnatomicalDirection,
                             convention: MedicalCoordinateConvention) throws -> UnitVector3D {
    func component(_ positive: AnatomicalDirection) -> Double {
      direction == positive ? 1 : direction == positive.opposite ? -1 : 0
    }
    return try UnitVector3D(x: component(convention.positiveX),
        y: component(convention.positiveY), z: component(convention.positiveZ))
  }
}

public enum MedicalReformatMode: String, CaseIterable, Hashable, Sendable {
  case slice
  case maximumIntensity
  case minimumIntensity
  case averageIntensity

  var reduction: ScalarSampleReduction {
    switch self {
    case .slice, .averageIntensity: .mean
    case .maximumIntensity: .maximum
    case .minimumIntensity: .minimum
    }
  }
}

/// Calibrated, coverage-weighted profile version 1. Samples include both slab
/// endpoints and are centred on the prescribed plane. Zero thickness produces
/// exactly one sample. AIP weights included interpolation coverage; it does not
/// fabricate a zero-intensity contribution outside the source or in padding.
public struct MedicalSlabPrescription: Hashable, Sendable {
  public let mode: MedicalReformatMode
  public let thicknessMM: Double
  public let depth: ScalarSamplingDepth
  public let effectiveSampleSpacingMM: Double

  public init(mode: MedicalReformatMode, thicknessMM: Double,
              maximumSampleSpacingMM: Double, maximumSamples: Int) throws {
    guard thicknessMM.isFinite, thicknessMM >= 0,
          maximumSampleSpacingMM.isFinite, maximumSampleSpacingMM > 0,
          maximumSamples > 0, mode != .slice || thicknessMM == 0 else {
      throw MedicalReformatRefusal.invalidSlabPrescription
    }
    let sampleCount: Int
    if thicknessMM == 0 {
      sampleCount = 1
    } else {
      let intervals = (thicknessMM / maximumSampleSpacingMM).rounded(.up)
      guard intervals.isFinite, let count = Int(exactly: max(2, intervals + 1)),
            count <= maximumSamples else {
        throw MedicalReformatRefusal.depthSampleLimitExceeded
      }
      sampleCount = count
    }
    self.mode = mode
    self.thicknessMM = thicknessMM == 0 ? 0 : thicknessMM
    do {
      depth = try ScalarSamplingDepth(firstOffset: -thicknessMM * 0.5,
          lastOffset: thicknessMM * 0.5, sampleCount: sampleCount)
    } catch {
      throw MedicalReformatRefusal.invalidSlabPrescription
    }
    effectiveSampleSpacingMM = sampleCount == 1 ? 0 : thicknessMM / Double(sampleCount - 1)
  }
}

/// Medical prescription compiled into one generic Core numerical request.
/// Execution, allocations, scheduling and presentation remain Core concerns.
public struct MedicalReformatPlan: Sendable {
  public let prescription: MedicalPlanePrescription
  public let slab: MedicalSlabPrescription
  public let request: ScalarGridSamplingRequest
  public let outputValueDomain: ScalarValueDomainDescriptor
  public let contentIdentity: VoxeliaDigest

  public init(source: MedicalReformatSource, prescription: MedicalPlanePrescription,
              slab: MedicalSlabPrescription, interpolation: ScalarInterpolation) throws {
    guard source.coordinateSpaceIdentity == prescription.coordinateSpaceIdentity else {
      throw MedicalReformatRefusal.coordinateSpaceMismatch
    }
    guard source.convention == prescription.convention else {
      throw MedicalReformatRefusal.coordinateConventionMismatch
    }
    // Keep the source-only guard at planning as well as ingress: a presentation
    // derivative can never become the numerical input by rebuilding a plan.
    do { _ = try source.field.requireSourceVolume() }
    catch { throw MedicalReformatRefusal.originalSourceRequired }
    self.prescription = prescription
    self.slab = slab
    request = try ScalarGridSamplingRequest(field: source.field, grid: prescription.grid,
        depth: slab.depth, interpolation: interpolation,
        values: .pipeline(source.valuePipeline), reduction: slab.mode.reduction)
    outputValueDomain = source.valuePipeline.outputDomain
    var encoder = CanonicalDigestEncoder(domain: try VoxeliaDigestDomain("voxelia.medical.reformat-calibrated-coverage.v1"))
    encoder.append(request.contentIdentity)
    encoder.append(source.coordinateSpaceIdentity.digest)
    encoder.append(source.convention.identifier.rawValue)
    encoder.append(source.convention.positiveX.rawValue)
    encoder.append(source.convention.positiveY.rawValue)
    encoder.append(source.convention.positiveZ.rawValue)
    encoder.append(slab.mode.rawValue)
    contentIdentity = encoder.finalize()
  }
}
