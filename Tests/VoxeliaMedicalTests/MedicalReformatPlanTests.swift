// SPDX-License-Identifier: MIT

import Testing
import VoxeliaCore
import VoxeliaImaging
import VoxeliaMedical
import VoxeliaSpatial
import VoxeliaStorage

@Suite("Medical source-resolution reformat plans")
struct MedicalReformatPlanTests {
  @Test("radiological screen axes retain anatomical meaning in LPS and RAS")
  func referencePlanes() throws {
    for convention in [try MedicalCoordinateConvention.leftPosteriorSuperior, try .rightAnteriorSuperior] {
      let sign = convention.positiveX == .left ? 1.0 : -1.0
      for (orientation, right, bottom, normal, x, y, z) in [
        (MedicalReferenceOrientation.axial, "L", "P", "S", [sign, 0, 0], [0, sign, 0], [0, 0, 1]),
        (.coronal, "L", "I", "P", [sign, 0, 0], [0, 0, -1], [0, sign, 0]),
        (.sagittal, "P", "I", "R", [0, sign, 0], [0, 0, -1], [-sign, 0, 0]),
      ] {
        let plane = try MedicalPlanePrescription.radiological(orientation,
            firstCenter: .init(x: 10, y: 20, z: 30), columns: 2, rows: 3,
            columnSpacingMM: 0.5, rowSpacingMM: 2, coordinateSpaceIdentity: identity(1), convention: convention)
        #expect(plane.rightEdge.description == right)
        #expect(plane.bottomEdge.description == bottom)
        #expect(plane.throughPlaneDirection.description == normal)
        let frame = plane.grid.frame
        #expect([frame.xAxis.x, frame.xAxis.y, frame.xAxis.z] == x)
        #expect([frame.yAxis.x, frame.yAxis.y, frame.yAxis.z] == y)
        #expect([frame.zAxis.x, frame.zAxis.y, frame.zAxis.z] == z)
        #expect(try plane.grid.point(column: 0, row: 0) == FinitePoint3D(x: 10, y: 20, z: 30))
      }
    }
  }

  @Test("Medical plans reduce calibrated intensities through Core and preserve the output domain")
  func calibratedProjections() throws {
    let source = try source()
    let plane = try plane(source, originZ: 1)
    var identities = Set<String>()
    for (mode, expected) in [(MedicalReformatMode.maximumIntensity, 80.0), (.minimumIntensity, 40), (.averageIntensity, 60)] {
      let slab = try MedicalSlabPrescription(mode: mode, thicknessMM: 2, maximumSampleSpacingMM: 1, maximumSamples: 3)
      let plan = try MedicalReformatPlan(source: source, prescription: plane, slab: slab, interpolation: .linear)
      let result = try ScalarGridSampling.execute(plan.request, budget: .init(maximumOutputBytes: 128, maximumSampleCount: 3))
      let sample = try #require(result.samples[0])
      #expect(abs(sample.value - expected) < 1e-12 && sample.coverage == 1)
      #expect(plan.outputValueDomain == source.valuePipeline.outputDomain)
      #expect(plan.request.field.fieldIdentity == source.field.fieldIdentity)
      identities.insert(plan.contentIdentity.hex)
    }
    #expect(identities.count == 3)
    #expect(try source.field.volume.storedInteger(x: 0, y: 0, z: 2) == 30)
  }

  @Test("derived presentation fields cannot enter source-resolution planning")
  func sourceOnly() throws {
    let original = try source()
    let derivative = try original.field.deriving(original.field.volume, operation: identity(9))
    #expect(throws: MedicalReformatRefusal.originalSourceRequired) {
      try MedicalReformatSource(field: derivative, coordinateSpaceIdentity: original.coordinateSpaceIdentity,
          convention: original.convention, valuePipeline: original.valuePipeline)
    }
  }

  @Test("a plane in another coordinate space or convention requires explicit external alignment")
  func coordinateApplicability() throws {
    let source = try source()
    let plane = try plane(source, originZ: 1)
    let slab = try MedicalSlabPrescription(mode: .slice, thicknessMM: 0, maximumSampleSpacingMM: 1, maximumSamples: 1)
    let foreign = MedicalPlanePrescription(grid: plane.grid, coordinateSpaceIdentity: try identity(2), convention: source.convention)
    #expect(throws: MedicalReformatRefusal.coordinateSpaceMismatch) {
      try MedicalReformatPlan(source: source, prescription: foreign, slab: slab, interpolation: .linear)
    }
    let otherConvention = MedicalPlanePrescription(grid: plane.grid,
        coordinateSpaceIdentity: source.coordinateSpaceIdentity, convention: try .rightAnteriorSuperior)
    #expect(throws: MedicalReformatRefusal.coordinateConventionMismatch) {
      try MedicalReformatPlan(source: source, prescription: otherConvention, slab: slab, interpolation: .linear)
    }
  }

  @Test("slab sampling is endpoint-inclusive, bounded and unambiguous at zero thickness")
  func slabPrescription() throws {
    let slab = try MedicalSlabPrescription(mode: .maximumIntensity, thicknessMM: 2.5,
        maximumSampleSpacingMM: 1, maximumSamples: 4)
    #expect(slab.depth.sampleCount == 4)
    #expect(try slab.depth.offset(at: 0) == -1.25)
    #expect(try slab.depth.offset(at: 3) == 1.25)
    #expect(slab.effectiveSampleSpacingMM == 2.5/3)
    let slice = try MedicalSlabPrescription(mode: .slice, thicknessMM: 0,
        maximumSampleSpacingMM: 1, maximumSamples: 1)
    #expect(slice.depth.sampleCount == 1 && slice.effectiveSampleSpacingMM == 0)
    #expect(throws: MedicalReformatRefusal.depthSampleLimitExceeded) {
      try MedicalSlabPrescription(mode: .maximumIntensity, thicknessMM: 2.5, maximumSampleSpacingMM: 1, maximumSamples: 3)
    }
    for thickness in [-1, Double.nan, Double.infinity] {
      #expect(throws: MedicalReformatRefusal.invalidSlabPrescription) {
        try MedicalSlabPrescription(mode: .averageIntensity, thicknessMM: thickness, maximumSampleSpacingMM: 1, maximumSamples: 4)
      }
    }
    #expect(throws: MedicalReformatRefusal.invalidSlabPrescription) {
      try MedicalSlabPrescription(mode: .slice, thicknessMM: 1, maximumSampleSpacingMM: 1, maximumSamples: 4)
    }
    #expect(throws: MedicalReformatRefusal.invalidSlabPrescription) {
      try MedicalSlabPrescription(mode: .averageIntensity, thicknessMM: Double.leastNonzeroMagnitude,
          maximumSampleSpacingMM: 1, maximumSamples: 4)
    }
    #expect(MedicalReformatRefusal.allCases.map(\.rawValue) == [
      "VOX-MED-RFM-001", "VOX-MED-RFM-002", "VOX-MED-RFM-003", "VOX-MED-RFM-004", "VOX-MED-RFM-005"])
  }

  private func identity(_ value: UInt8) throws -> VoxeliaOpaqueIdentity {
    VoxeliaOpaqueIdentity(domain: try VoxeliaDigestDomain("voxelia.validation.medical-reformat.v1"), canonicalPayload: [value])
  }

  private func source() throws -> MedicalReformatSource {
    let dimensions = try VolumeDimensions(x: 1, y: 1, z: 3)
    let calibration = try LinearCalibration(slope: -2, intercept: 100)
    let volume = try NativeScalarVolume(storage: ImmutableByteStorage(copying: [10, 20, 30],
        budget: .init(maximumBytes: 3)), layout: .init(dimensions: dimensions, encoding: .unsignedInteger8, components: [.scalar]),
        byteOrder: .littleEndian, significantBits: .fullWidth(for: .unsignedInteger8), calibration: calibration,
        polarity: .lowValuesDark, geometry: .init(dimensions: dimensions, origin: .init(x: 0, y: 0, z: 0),
          xDirection: .init(x: 1, y: 0, z: 0), yDirection: .init(x: 0, y: 1, z: 0), zDirection: .init(x: 0, y: 0, z: 1),
          spacing: .init(x: 1, y: 1, z: 1), requiring: .rightHanded), sourceIdentity: identity(0))
    let input = try ScalarValueDomainDescriptor(identity: .init(opaqueIdentity: identity(3)), unit: nil, provenance: nil)
    let output = try MedicalScalarValueIdentityLibrary.computedTomographyHounsfieldDescriptor(provenance: nil)
    let pipeline = try ScalarValuePipeline(inputDomain: input, outputDomain: output, transform: .affine(.init(calibration)))
    return try MedicalReformatSource(field: .init(sourceVolume: volume), coordinateSpaceIdentity: identity(1),
        convention: .leftPosteriorSuperior, valuePipeline: pipeline)
  }

  private func plane(_ source: MedicalReformatSource, originZ: Double) throws -> MedicalPlanePrescription {
    try .radiological(.axial, firstCenter: .init(x: 0, y: 0, z: originZ), columns: 1, rows: 1,
        columnSpacingMM: 1, rowSpacingMM: 1, coordinateSpaceIdentity: source.coordinateSpaceIdentity,
        convention: source.convention)
  }
}
