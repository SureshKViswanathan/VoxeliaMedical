// SPDX-License-Identifier: MIT

import Foundation
import Testing
import VoxeliaCore
import VoxeliaImaging
import VoxeliaMedical
import VoxeliaSpatial
import VoxeliaStorage

@Suite("Medical oriented whole-volume projections")
struct MedicalOrientedVolumeProjectionTests {
  @Test("oblique and reflected full-support corners remain inside both frame handednesses")
  func corners() throws {
    for reflected in [false, true] {
      for leftHanded in [false, true] {
        let original = try source(reflected: reflected, leftHanded: leftHanded, oblique: true)
        for reference in MedicalReferenceOrientation.allCases {
          let orientation = try orientation(original, reference: reference)
          for angle in [0.0, 0.17, -.pi / 3, .pi / 2, .pi, 2 * .pi] {
            let projection = try make(original, orientation: orientation, angle: angle)
            let grid = projection.prescription.grid
            #expect(grid.frame.handedness == orientation.grid.frame.handedness)
            #expect(grid.columnSpacing <= 1 && grid.rowSpacing <= 1)
            #expect(projection.slab.effectiveSampleSpacingMM <= 1)
            // Independent affine corner expansion and dot products, without
            // calling Core's projected bounds or inverse transform.
            let sign = reflected ? -1.0 : 1.0
            for x in [-0.5, 2.5] {
              for y in [-0.5, 1.5] {
                for z in [-0.5, 3.5] {
                  let dx = 10 + sign * 0.6 * x * 2 - 0.8 * y * 3 - grid.frame.origin.x
                  let dy = -20 + sign * 0.8 * x * 2 + 0.6 * y * 3 - grid.frame.origin.y
                  let dz = 30 + z * 5 - grid.frame.origin.z
                  func dot(_ axis: UnitVector3D) -> Double {
                    dx * axis.x + dy * axis.y + dz * axis.z
                  }
                  let column = dot(grid.frame.xAxis) / grid.columnSpacing
                  let row = dot(grid.frame.yAxis) / grid.rowSpacing
                  let depth = dot(grid.frame.zAxis)
                  #expect(column >= -0.5 - 1e-9 && column <= Double(grid.columns) - 0.5 + 1e-9)
                  #expect(row >= -0.5 - 1e-9 && row <= Double(grid.rows) - 0.5 + 1e-9)
                  #expect(abs(depth) <= projection.slab.thicknessMM / 2 + 1e-9)
                }
              }
            }
          }
        }
      }
    }
  }

  @Test("physical depth is explicit and prior centre-range projection remains unchanged")
  func supportPolicy() throws {
    let original = try source()
    let sampling = try sampling()
    let stack = try MedicalReferencePlaneStack(source: original, orientation: .axial, sampling: sampling)
    let prior = try MedicalFullDepthProjection(stack: stack, mode: .maximumIntensity,
      maximumSampleSpacingMM: 1, maximumSamples: 128)
    let projection = try make(original, orientation: stack.prescription(at: 0))
    #expect(prior.slab.thicknessMM == 15)
    #expect(projection.slab.thicknessMM == 20)
    #expect(projection.prescription.grid == prior.prescription.grid)
    #expect(projection.slab.depth.sampleCount == 21)
    #expect(projection.prescription.grid.columns == 6 && projection.prescription.grid.rows == 6)
  }

  @Test("every projection reducer retains calibrated source values and partial coverage")
  func calibratedSampling() throws {
    let original = try source(constant: true)
    for mode in [MedicalReformatMode.maximumIntensity, .minimumIntensity, .averageIntensity] {
      for interpolation in [ScalarInterpolation.nearest, .linear] {
        let projection = try MedicalOrientedVolumeProjection(source: original,
          orientation: orientation(original),
          rotationAxis: FiniteVector3D(x: 1, y: 1, z: 1).normalized(),
          angleRadians: 0.7, mode: mode, sampling: sampling())
        let plan = try projection.plan(source: original, interpolation: interpolation)
        let result = try ScalarGridSampling.execute(plan.request,
          budget: .init(maximumOutputBytes: 1_000_000, maximumSampleCount: 1_000_000))
        let included = result.samples.compactMap { $0 }
        #expect(!included.isEmpty)
        #expect(included.allSatisfy { abs($0.value - 16) < 1e-10 })
        #expect(included.contains { $0.coverage > 0 && $0.coverage < 1 })
        #expect(result.samples.contains { $0 == nil })
        #expect(plan.request.field.fieldIdentity == original.field.fieldIdentity)
        #expect(plan.outputValueDomain == original.valuePipeline.outputDomain)
      }
    }
  }

  @Test("display crop and translation do not crop the original source; repeated plans are identical")
  func sourceFramingAndReplay() throws {
    let original = try source()
    let initial = try orientation(original)
    let frame = initial.grid.frame
    let cropped = try MedicalPlanePrescription(grid: .init(frame: .init(
      origin: .init(x: 1e12, y: -1e12, z: 1e12), xAxis: frame.xAxis,
      yAxis: frame.yAxis, zAxis: frame.zAxis), columns: 1, rows: 1,
      columnSpacing: 100, rowSpacing: 200),
      coordinateSpaceIdentity: initial.coordinateSpaceIdentity, convention: initial.convention)
    let expected = try make(original, orientation: initial, angle: 0.4)
    for _ in 0..<100 {
      #expect(try make(original, orientation: cropped, angle: 0.4) == expected)
    }
    #expect(try make(original, angle: -0.4).contentIdentity != expected.contentIdentity)
    #expect(try make(original, angle: 0.4, mode: .minimumIntensity).contentIdentity != expected.contentIdentity)
  }

  @Test("foreign source, coordinate space, full convention and value pipeline refuse")
  func sourceBinding() throws {
    let original = try source()
    let initial = try orientation(original)
    let projection = try make(original)
    #expect(throws: MedicalOrientedVolumeProjectionRefusal.sourceMismatch) {
      try projection.plan(source: source(identityByte: 2), interpolation: .nearest)
    }
    let differentSpace = try MedicalReformatSource(field: original.field,
      coordinateSpaceIdentity: identity(9), convention: original.convention,
      valuePipeline: original.valuePipeline)
    #expect(throws: MedicalReformatRefusal.coordinateSpaceMismatch) {
      try make(differentSpace, orientation: initial)
    }
    #expect(throws: MedicalReformatRefusal.coordinateSpaceMismatch) {
      try projection.plan(source: differentSpace, interpolation: .nearest)
    }
    let changedConvention = try MedicalCoordinateConvention(identifier: original.convention.identifier,
      positiveX: .right, positiveY: .anterior, positiveZ: .superior)
    let differentConvention = try MedicalReformatSource(field: original.field,
      coordinateSpaceIdentity: original.coordinateSpaceIdentity, convention: changedConvention,
      valuePipeline: original.valuePipeline)
    #expect(throws: MedicalReformatRefusal.coordinateConventionMismatch) {
      try make(differentConvention, orientation: initial)
    }
    #expect(throws: MedicalReformatRefusal.coordinateConventionMismatch) {
      try projection.plan(source: differentConvention, interpolation: .nearest)
    }
    let pipeline = try ScalarValuePipeline(inputDomain: original.valuePipeline.inputDomain,
      outputDomain: original.valuePipeline.outputDomain,
      transform: .affine(.init(LinearCalibration(slope: 1, intercept: 0))))
    let differentValues = try MedicalReformatSource(field: original.field,
      coordinateSpaceIdentity: original.coordinateSpaceIdentity, convention: original.convention,
      valuePipeline: pipeline)
    #expect(throws: MedicalOrientedVolumeProjectionRefusal.valuePipelineMismatch) {
      try projection.plan(source: differentValues, interpolation: .nearest)
    }
  }

  @Test("slice, nonfinite rotation and insufficient counts refuse without coarsening")
  func limits() throws {
    let original = try source()
    #expect(throws: MedicalOrientedVolumeProjectionRefusal.projectionRequired) {
      try make(original, mode: .slice)
    }
    for angle in [Double.nan, .infinity, -.infinity] {
      #expect(throws: SpatialContractError.self) { try make(original, angle: angle) }
    }
    #expect(throws: ImagingContractError.self) {
      try make(original, sampling: sampling(columns: 1))
    }
    // Centre-range stack fits in 16 planes, but full support needs 21.
    #expect(throws: MedicalReformatRefusal.depthSampleLimitExceeded) {
      try make(original, sampling: sampling(planes: 16))
    }
  }

  private func make(_ source: MedicalReformatSource, orientation: MedicalPlanePrescription? = nil,
    angle: Double = 0, mode: MedicalReformatMode = .maximumIntensity,
    sampling: MedicalReferencePlaneSampling? = nil) throws -> MedicalOrientedVolumeProjection {
    let prescription = try orientation ?? self.orientation(source)
    return try .init(source: source, orientation: prescription,
      rotationAxis: prescription.grid.frame.yAxis, angleRadians: angle,
      mode: mode, sampling: sampling ?? self.sampling())
  }

  private func orientation(_ source: MedicalReformatSource,
    reference: MedicalReferenceOrientation = .axial) throws -> MedicalPlanePrescription {
    try MedicalReferencePlaneStack(source: source, orientation: reference,
      sampling: sampling()).prescription(at: 0)
  }

  private func sampling(columns: Int = 128, planes: Int = 128) throws -> MedicalReferencePlaneSampling {
    try .init(maximumInPlaneSpacingMM: 1, maximumThroughPlaneSpacingMM: 1,
      maximumColumns: columns, maximumRows: 128, maximumPlanes: planes)
  }

  private func identity(_ byte: UInt8) throws -> VoxeliaOpaqueIdentity {
    .init(domain: try .init("voxelia.validation.oriented-projection.v1"), canonicalPayload: [byte])
  }

  private func source(identityByte: UInt8 = 1, reflected: Bool = false,
    leftHanded: Bool = false, oblique: Bool = false, constant: Bool = false) throws -> MedicalReformatSource {
    let dimensions = try VolumeDimensions(x: 3, y: 2, z: 4)
    var bytes: [UInt8] = []
    for value in 0..<24 { bytes += [UInt8(constant ? 42 : value), 0] }
    let sign = reflected ? -1.0 : 1.0
    let calibration = try LinearCalibration(slope: -2, intercept: 100)
    let volume = try NativeScalarVolume(storage: ImmutableByteStorage(copying: bytes,
      budget: .init(maximumBytes: bytes.count)),
      layout: .init(dimensions: dimensions, encoding: .unsignedInteger16, components: [.scalar]),
      byteOrder: .littleEndian, significantBits: .fullWidth(for: .unsignedInteger16),
      calibration: calibration, polarity: .lowValuesDark,
      geometry: .init(dimensions: dimensions, origin: .init(x: 10, y: -20, z: 30),
        xDirection: .init(x: sign * (oblique ? 0.6 : 1), y: sign * (oblique ? 0.8 : 0), z: 0),
        yDirection: .init(x: oblique ? -0.8 : 0, y: oblique ? 0.6 : 1, z: 0),
        zDirection: .init(x: 0, y: 0, z: 1), spacing: .init(x: 2, y: 3, z: 5)),
      sourceIdentity: identity(identityByte))
    let domain = try ScalarValueDomainDescriptor(identity: .init(opaqueIdentity: identity(3)),
      unit: nil, provenance: nil)
    let pipeline = try ScalarValuePipeline(inputDomain: domain,
      outputDomain: MedicalScalarValueIdentityLibrary.computedTomographyHounsfieldDescriptor(provenance: nil),
      transform: .affine(.init(calibration)))
    let convention = try MedicalCoordinateConvention(identifier: .init("test.projection.convention"),
      positiveX: .left, positiveY: .posterior, positiveZ: leftHanded ? .inferior : .superior)
    return try .init(field: .init(sourceVolume: volume), coordinateSpaceIdentity: identity(4),
      convention: convention, valuePipeline: pipeline)
  }
}
