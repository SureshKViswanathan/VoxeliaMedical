// SPDX-License-Identifier: MIT

import Testing
import VoxeliaCore
import VoxeliaImaging
import VoxeliaMedical
import VoxeliaSpatial
import VoxeliaStorage

@Suite("Medical applicability of the shared physical viewport")
struct MedicalPlaneViewportTests {
  @Test("96 reference-plane transforms retain correct anatomical labels in LPS and RAS")
  func anatomicalLabels() throws {
    // Independently tabulated axial right/bottom labels. Coronal and sagittal
    // tables replace the reference directions, with the same screen operations.
    let axial = [
      [("L", "P"), ("A", "L"), ("R", "A"), ("P", "R")],
      [("R", "P"), ("A", "R"), ("L", "A"), ("P", "L")],
      [("L", "A"), ("P", "L"), ("R", "P"), ("A", "R")],
      [("R", "A"), ("P", "R"), ("L", "P"), ("A", "L")],
    ]
    for convention in [try MedicalCoordinateConvention.leftPosteriorSuperior, try .rightAnteriorSuperior] {
      for (orientation, directions, normal) in [
        (MedicalReferenceOrientation.axial, ["L": "L", "P": "P", "R": "R", "A": "A"], "S"),
        (.coronal, ["L": "L", "P": "I", "R": "R", "A": "S"], "P"),
        (.sagittal, ["L": "P", "P": "I", "R": "A", "A": "S"], "R"),
      ] {
        let reference = try plane(orientation, convention: convention)
        for flags in 0..<4 {
          for (index, turn) in ScalarPlaneQuarterTurn.allCases.enumerated() {
            let view = try MedicalPlaneViewport(referencePrescription: reference,
                columns: 8, rows: 6, magnification: 1.5, translation: .init(x: 2, y: -3),
                quarterTurn: turn, reflectColumns: flags & 1 != 0, reflectRows: flags & 2 != 0)
            #expect(view.prescription.rightEdge.description == directions[axial[flags][index].0])
            #expect(view.prescription.bottomEdge.description == directions[axial[flags][index].1])
            #expect(view.prescription.throughPlaneDirection.description == normal)
            #expect(view.prescription.coordinateSpaceIdentity == reference.coordinateSpaceIdentity)
            #expect(view.prescription.convention == convention)
            #expect(view.referencePrescription == reference)
          }
        }
      }
    }
  }

  @Test("identity distinguishes geometry, coordinate space and convention without selecting a display")
  func identityAndApplicability() throws {
    let reference = try plane(.axial, convention: .leftPosteriorSuperior)
    let baseline = try MedicalPlaneViewport(referencePrescription: reference, columns: 8, rows: 6)
    let repeated = try MedicalPlaneViewport(referencePrescription: reference, columns: 8, rows: 6)
    #expect(repeated == baseline)
    let foreign = MedicalPlanePrescription(grid: reference.grid,
        coordinateSpaceIdentity: try identity(2), convention: reference.convention)
    let otherConvention = MedicalPlanePrescription(grid: reference.grid,
        coordinateSpaceIdentity: reference.coordinateSpaceIdentity, convention: try .rightAnteriorSuperior)
    let changedSpace = try MedicalPlaneViewport(referencePrescription: foreign, columns: 8, rows: 6)
    let changedConvention = try MedicalPlaneViewport(referencePrescription: otherConvention, columns: 8, rows: 6)
    let changedGeometry = try MedicalPlaneViewport(referencePrescription: reference, columns: 8, rows: 6,
        translation: .init(x: 1, y: 0))
    #expect(changedSpace.geometry == baseline.geometry && changedConvention.geometry == baseline.geometry)
    #expect(Set([baseline, changedSpace, changedConvention, changedGeometry].map(\.contentIdentity)).count == 4)
  }

  @Test("transformed prescription preserves calibrated Medical slab execution and spatial refusal")
  func calibratedSampling() throws {
    let source = try source()
    let reference = try MedicalPlanePrescription.radiological(.axial,
        firstCenter: .init(x: 0, y: 0, z: 0), columns: 2, rows: 2,
        columnSpacingMM: 1, rowSpacingMM: 1,
        coordinateSpaceIdentity: source.coordinateSpaceIdentity, convention: source.convention)
    let viewport = try MedicalPlaneViewport(referencePrescription: reference,
        columns: 2, rows: 2, quarterTurn: .clockwise90)
    let slab = try MedicalSlabPrescription(mode: .slice, thicknessMM: 0,
        maximumSampleSpacingMM: 1, maximumSamples: 1)
    let plan = try MedicalReformatPlan(source: source, prescription: viewport.prescription,
        slab: slab, interpolation: .linear)
    let result = try ScalarGridSampling.execute(plan.request,
        budget: .init(maximumOutputBytes: 512, maximumSampleCount: 4))
    // Stored [1,2;3,4] rotated clockwise is [3,1;4,2]; calibration is 2*x-100 HU.
    #expect(result.samples.map { $0?.value } == [-94, -98, -92, -96])
    #expect(plan.outputValueDomain == source.valuePipeline.outputDomain)
    #expect(plan.request.field.fieldIdentity == source.field.fieldIdentity)
    #expect(try source.field.volume.storedInteger(x: 0, y: 0, z: 0) == 1)
    let foreign = MedicalPlanePrescription(grid: reference.grid,
        coordinateSpaceIdentity: try identity(2), convention: reference.convention)
    let foreignView = try MedicalPlaneViewport(referencePrescription: foreign, columns: 2, rows: 2)
    #expect(throws: MedicalReformatRefusal.coordinateSpaceMismatch) {
      try MedicalReformatPlan(source: source, prescription: foreignView.prescription, slab: slab, interpolation: .linear)
    }
  }

  @Test("Medical delegates physical geometry admission to Core")
  func admission() throws {
    let reference = try plane(.axial, convention: .leftPosteriorSuperior)
    #expect(throws: ImagingContractError.invalidSamplingGrid) {
      try MedicalPlaneViewport(referencePrescription: reference, columns: 0, rows: 6)
    }
    #expect(throws: ImagingContractError.invalidSamplingGrid) {
      try MedicalPlaneViewport(referencePrescription: reference, columns: 8, rows: 6, magnification: .nan)
    }
  }

  private func plane(_ orientation: MedicalReferenceOrientation,
                     convention: MedicalCoordinateConvention) throws -> MedicalPlanePrescription {
    try .radiological(orientation, firstCenter: .init(x: 10, y: 20, z: 30),
        columns: 4, rows: 3, columnSpacingMM: 2, rowSpacingMM: 0.5,
        coordinateSpaceIdentity: identity(1), convention: convention)
  }

  private func identity(_ value: UInt8) throws -> VoxeliaOpaqueIdentity {
    VoxeliaOpaqueIdentity(domain: try VoxeliaDigestDomain("voxelia.validation.medical-viewport.v1"), canonicalPayload: [value])
  }

  private func source() throws -> MedicalReformatSource {
    let dimensions = try VolumeDimensions(x: 2, y: 2, z: 1)
    let calibration = try LinearCalibration(slope: 2, intercept: -100)
    let volume = try NativeScalarVolume(storage: ImmutableByteStorage(copying: [1, 2, 3, 4], budget: .init(maximumBytes: 4)),
        layout: .init(dimensions: dimensions, encoding: .unsignedInteger8, components: [.scalar]),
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
}
