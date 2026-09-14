// SPDX-License-Identifier: MIT

import Testing
import VoxeliaCore
import VoxeliaImaging
import VoxeliaMedical
import VoxeliaSpatial
import VoxeliaStorage

@Suite("Medical whole-original-source reference planes")
struct MedicalReferencePlaneStackTests {
  @Test("LPS and RAS reference stacks use established radiological axes and complete support")
  func anatomicalFramesAndSupport() throws {
    let lps = try MedicalCoordinateConvention.leftPosteriorSuperior
    let ras = try MedicalCoordinateConvention.rightAnteriorSuperior
    let expectations: [(MedicalCoordinateConvention, MedicalReferenceOrientation, [Double], Int, Int, Int)] = [
      (lps, .axial, [9.5, 19, 30], 6, 6, 16),
      (lps, .coronal, [9.5, 20, 47], 6, 20, 4),
      (lps, .sagittal, [14, 19, 47], 6, 20, 5),
      (ras, .axial, [14.5, 24, 30], 6, 6, 16),
      (ras, .coronal, [14.5, 23, 47], 6, 20, 4),
      (ras, .sagittal, [10, 24, 47], 6, 20, 5),
    ]
    for (convention, orientation, position, columns, rows, planes) in expectations {
      let original = try source(convention: convention, dimensions: .init(x: 3, y: 2, z: 4),
          origin: .init(x: 10, y: 20, z: 30), spacing: .init(x: 2, y: 3, z: 5))
      let stack = try MedicalReferencePlaneStack(source: original, orientation: orientation, sampling: sampling())
      let first = try stack.prescription(at: 0)
      #expect(first.grid.columns == columns && first.grid.rows == rows && stack.geometry.planeCount == planes)
      #expect(first.grid.frame.origin == (try FinitePoint3D(x: position[0], y: position[1], z: position[2])))
      let labels: [MedicalReferenceOrientation: [String]] = [.axial: ["L", "P", "S"],
          .coronal: ["L", "I", "P"], .sagittal: ["P", "I", "R"]]
      #expect([first.rightEdge.description, first.bottomEdge.description, first.throughPlaneDirection.description]
          == labels[orientation])
      #expect(first.coordinateSpaceIdentity == original.coordinateSpaceIdentity && first.convention == convention)
      #expect(stack.sourceFieldIdentity == original.field.fieldIdentity)
      // Constructing the last plane verifies the complete requested depth; it
      // is not an implicit active slice or a capped legacy camera sample count.
      #expect(try stack.prescription(at: planes - 1).grid.frame.zAxis == first.grid.frame.zAxis)
    }
  }

  @Test("the extracted frame helper preserves all existing explicit radiological prescriptions")
  func explicitPrescriptionFrameCompatibility() throws {
    for convention in [try MedicalCoordinateConvention.leftPosteriorSuperior, try .rightAnteriorSuperior] {
      for orientation in MedicalReferenceOrientation.allCases {
        let origin = try FinitePoint3D(x: 7, y: 11, z: 13)
        let frame = try MedicalPlanePrescription.radiologicalFrame(orientation, origin: origin, convention: convention)
        let plane = try MedicalPlanePrescription.radiological(orientation, firstCenter: origin,
            columns: 9, rows: 7, columnSpacingMM: 0.7, rowSpacingMM: 1.3,
            coordinateSpaceIdentity: identity(1), convention: convention)
        #expect(frame == plane.grid.frame)
      }
    }
  }

  @Test("calibrated axial, coronal and sagittal planes sample the original field")
  func calibratedOriginalSampling() throws {
    let original = try source()
    let expected: [(MedicalReferenceOrientation, [Double?])] = [
      (.axial, [-800, -798, -780, -778]),
      (.coronal, [-780, -778, -980, -978]),
      (.sagittal, [-800, -780, -1000, -980]),
    ]
    let slab = try MedicalSlabPrescription(mode: .slice, thicknessMM: 0,
        maximumSampleSpacingMM: 1, maximumSamples: 1)
    for (orientation, values) in expected {
      let stack = try MedicalReferencePlaneStack(source: original, orientation: orientation, sampling: sampling())
      let plane = try stack.prescription(at: 1)
      let plan = try MedicalReformatPlan(source: original, prescription: plane, slab: slab, interpolation: .nearest)
      let output = try ScalarGridSampling.execute(plan.request,
          budget: .init(maximumOutputBytes: 512, maximumSampleCount: 4))
      #expect(output.samples.map { $0?.value } == values)
      #expect(plan.request.field.fieldIdentity == original.field.fieldIdentity)
      #expect(plan.outputValueDomain == original.valuePipeline.outputDomain)
      #expect(try original.field.volume.storedInteger(x: 0, y: 0, z: 0) == 0)
    }
  }

  @Test("single-slice and single-voxel sources retain usable medical reference planes")
  func singletonSources() throws {
    for dimensions in [try VolumeDimensions(x: 1, y: 1, z: 1), try .init(x: 2, y: 2, z: 1)] {
      let original = try source(dimensions: dimensions)
      for orientation in MedicalReferenceOrientation.allCases {
        let stack = try MedicalReferencePlaneStack(source: original, orientation: orientation, sampling: sampling())
        let first = try stack.prescription(at: 0)
        #expect(first.grid.pixelCount > 0 && stack.geometry.planeCount > 0)
        if orientation == .axial || dimensions.voxelCount == 1 {
          #expect(stack.geometry.planeCount == 1 && stack.geometry.planeSpacing == 0)
        }
        let slab = try MedicalSlabPrescription(mode: .slice, thicknessMM: 0,
            maximumSampleSpacingMM: 1, maximumSamples: 1)
        let plan = try MedicalReformatPlan(source: original, prescription: first, slab: slab, interpolation: .nearest)
        let result = try ScalarGridSampling.execute(plan.request,
            budget: .init(maximumOutputBytes: 512, maximumSampleCount: 4))
        #expect(result.samples.allSatisfy { $0 != nil })
      }
    }
  }

  @Test("source, coordinate-space, convention and policy are distinct authorities")
  func identityAndSpatialApplicability() throws {
    let original = try source()
    let baseline = try MedicalReferencePlaneStack(source: original, orientation: .axial, sampling: sampling())
    let otherField = try source(sourceIdentifier: 2)
    let foreignSpace = try MedicalReformatSource(field: original.field, coordinateSpaceIdentity: identity(7),
        convention: original.convention, valuePipeline: original.valuePipeline)
    let alternateConvention = try MedicalReformatSource(field: original.field,
        coordinateSpaceIdentity: original.coordinateSpaceIdentity, convention: .rightAnteriorSuperior,
        valuePipeline: original.valuePipeline)
    let variants = try [otherField, foreignSpace, alternateConvention].map {
      try MedicalReferencePlaneStack(source: $0, orientation: .axial, sampling: sampling())
    }
    #expect(Set(([baseline] + variants).map(\.contentIdentity)).count == 4)
    #expect(baseline.geometry == variants[0].geometry && baseline.geometry == variants[1].geometry)
    let differentLimit = try MedicalReferencePlaneStack(source: original, orientation: .axial,
        sampling: sampling(maximumColumns: 3))
    #expect(differentLimit.contentIdentity != baseline.contentIdentity)
    let slab = try MedicalSlabPrescription(mode: .slice, thicknessMM: 0,
        maximumSampleSpacingMM: 1, maximumSamples: 1)
    #expect(throws: MedicalReformatRefusal.coordinateSpaceMismatch) {
      try MedicalReformatPlan(source: original, prescription: variants[1].prescription(at: 0),
          slab: slab, interpolation: .nearest)
    }
  }

  @Test("unsupported limits and derived fields refuse without repaired geometry or source promotion")
  func explicitRefusals() throws {
    let original = try source()
    #expect(throws: ImagingContractError.samplingBudgetExceeded(field: .sampleCount, required: 2, maximum: 1)) {
      try MedicalReferencePlaneStack(source: original, orientation: .axial, sampling: sampling(maximumColumns: 1))
    }
    #expect(throws: ImagingContractError.self) {
      try MedicalReferencePlaneSampling(maximumInPlaneSpacingMM: .nan, maximumThroughPlaneSpacingMM: 1,
          maximumColumns: 2, maximumRows: 2, maximumPlanes: 2)
    }
    let derived = try original.field.deriving(original.field.volume, operation: identity(9))
    #expect(throws: MedicalReformatRefusal.originalSourceRequired) {
      try MedicalReformatSource(field: derived, coordinateSpaceIdentity: original.coordinateSpaceIdentity,
          convention: original.convention, valuePipeline: original.valuePipeline)
    }
    let stack = try MedicalReferencePlaneStack(source: original, orientation: .axial, sampling: sampling())
    #expect(throws: ImagingContractError.indexOutOfBounds(axis: .z, index: 2, upperBound: 2)) {
      try stack.prescription(at: 2)
    }
  }

  private func sampling(maximumColumns: Int = 64) throws -> MedicalReferencePlaneSampling {
    try .init(maximumInPlaneSpacingMM: 1, maximumThroughPlaneSpacingMM: 1,
        maximumColumns: maximumColumns, maximumRows: 64, maximumPlanes: 64)
  }

  private func identity(_ value: UInt8) throws -> VoxeliaOpaqueIdentity {
    VoxeliaOpaqueIdentity(domain: try VoxeliaDigestDomain("voxelia.validation.medical-reference-stack.v1"),
        canonicalPayload: [value])
  }

  private func source(convention: MedicalCoordinateConvention? = nil, dimensions: VolumeDimensions? = nil,
                      origin: FinitePoint3D? = nil, spacing: VoxelSpacing3D? = nil,
                      sourceIdentifier: UInt8 = 0) throws -> MedicalReformatSource {
    let dimensions = try dimensions ?? VolumeDimensions(x: 2, y: 2, z: 2)
    var bytes: [UInt8] = []
    for z in 0..<dimensions.z {
      for y in 0..<dimensions.y {
        for x in 0..<dimensions.x {
          let value = UInt16(x + 10 * y + 100 * z)
          bytes += [UInt8(truncatingIfNeeded: value), UInt8(truncatingIfNeeded: value >> 8)]
        }
      }
    }
    let calibration = try LinearCalibration(slope: 2, intercept: -1000)
    let volume = try NativeScalarVolume(storage: ImmutableByteStorage(copying: bytes,
        budget: .init(maximumBytes: bytes.count)),
        layout: .init(dimensions: dimensions, encoding: .unsignedInteger16, components: [.scalar]),
        byteOrder: .littleEndian, significantBits: .fullWidth(for: .unsignedInteger16), calibration: calibration,
        polarity: .lowValuesDark, geometry: .init(dimensions: dimensions, origin: origin ?? .init(x: 0, y: 0, z: 0),
          xDirection: .init(x: 1, y: 0, z: 0), yDirection: .init(x: 0, y: 1, z: 0), zDirection: .init(x: 0, y: 0, z: 1),
          spacing: spacing ?? .init(x: 1, y: 1, z: 1)), sourceIdentity: identity(sourceIdentifier))
    let input = try ScalarValueDomainDescriptor(identity: .init(opaqueIdentity: identity(3)), unit: nil, provenance: nil)
    let output = try MedicalScalarValueIdentityLibrary.computedTomographyHounsfieldDescriptor(provenance: nil)
    let pipeline = try ScalarValuePipeline(inputDomain: input, outputDomain: output, transform: .affine(.init(calibration)))
    return try MedicalReformatSource(field: .init(sourceVolume: volume), coordinateSpaceIdentity: identity(1),
        convention: convention ?? .leftPosteriorSuperior, valuePipeline: pipeline)
  }
}
