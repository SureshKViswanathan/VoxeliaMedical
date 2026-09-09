// SPDX-License-Identifier: MIT

import Testing
import VoxeliaCore
import VoxeliaImaging
import VoxeliaMedical
import VoxeliaSpatial
import VoxeliaStorage

@Suite("Source-bound medical image locations")
struct MedicalImageGeometryTests {
  @Test("distance uses source millimetres and explicit uncertainty")
  func physicalDistance() throws {
    let original = try source(dimensions: .init(x: 4, y: 4, z: 2), spacing: .init(x: 2, y: 3, z: 5))
    let geometry = try MedicalImageGeometry(source: original)
    let plane = try MedicalPlanePrescription.radiological(.axial, firstCenter: .init(x: 0, y: 0, z: 0),
        columns: 4, rows: 4, columnSpacingMM: 2, rowSpacingMM: 3,
        coordinateSpaceIdentity: original.coordinateSpaceIdentity, convention: original.convention)
    let start = try geometry.centerPlaneLocation(at: .zero, in: plane)
    let end = try geometry.centerPlaneLocation(at: .init(x: 1.5, y: 4.0 / 3), in: plane)
    let measurement = try geometry.distance(from: start, to: end, coordinateStandardUncertaintyMM: 0.2)
    #expect(abs(measurement.value - 5) < 1e-12 && measurement.unit == .millimeter)
    #expect(abs(measurement.standardUncertainty - 0.08.squareRoot()) < 1e-12)
    #expect(start.sourceFieldIdentity == original.field.fieldIdentity)
    #expect(throws: MedicalContractError.negativeUncertainty) {
      try geometry.distance(from: start, to: end, coordinateStandardUncertaintyMM: -1)
    }
  }

  @Test("displayed viewport transforms round-trip the same source position")
  func transformedViewport() throws {
    let original = try source(dimensions: .init(x: 4, y: 4, z: 2))
    let geometry = try MedicalImageGeometry(source: original)
    let stack = try MedicalReferencePlaneStack(source: original, orientation: .axial, sampling: sampling())
    let reference = try stack.prescription(at: 1)
    let location = try geometry.centerPlaneLocation(at: .init(x: 1.25, y: 1.5), in: reference)
    for turn in [ScalarPlaneQuarterTurn.zero, .clockwise90, .clockwise180, .clockwise270] {
      let viewport = try MedicalPlaneViewport(referencePrescription: reference, columns: 400, rows: 300,
          magnification: 2, translation: .init(x: 3, y: -7), quarterTurn: turn, reflectColumns: true)
      let projected = try geometry.project(location, onto: viewport.prescription)
      #expect(abs(projected.depthOffset) < 1e-12)
      let back = try geometry.centerPlaneLocation(at: projected.pixel, in: viewport.prescription)
      #expect(try location.position.displacement(to: back.position).magnitude() < 1e-12)
    }
  }

  @Test("source, coordinate space and convention mismatches refuse")
  func bindingRefusals() throws {
    let original = try source()
    let geometry = try MedicalImageGeometry(source: original)
    let stack = try MedicalReferencePlaneStack(source: original, orientation: .axial, sampling: sampling())
    let plane = try stack.prescription(at: 0)
    let location = try geometry.centerPlaneLocation(at: .zero, in: plane)
    let others = try [source(sourceIdentifier: 7),
        MedicalReformatSource(field: original.field, coordinateSpaceIdentity: identity(7),
          convention: original.convention, valuePipeline: original.valuePipeline),
        MedicalReformatSource(field: original.field, coordinateSpaceIdentity: original.coordinateSpaceIdentity,
          convention: .rightAnteriorSuperior, valuePipeline: original.valuePipeline)]
    for other in others {
      let foreign = try MedicalImageGeometry(source: other)
      #expect(throws: (any Error).self) { try foreign.project(location, onto: plane) }
      #expect(throws: (any Error).self) { try foreign.distance(from: location, to: location) }
      let otherStack = try MedicalReferencePlaneStack(source: other, orientation: .axial, sampling: sampling())
      #expect(throws: (any Error).self) { try geometry.nearestPlaneIndex(to: location, in: otherStack) }
    }
    let foreignPlane = MedicalPlanePrescription(grid: plane.grid, coordinateSpaceIdentity: try identity(8),
        convention: original.convention)
    #expect(throws: MedicalReformatRefusal.coordinateSpaceMismatch) {
      try geometry.centerPlaneLocation(at: .zero, in: foreignPlane)
    }
  }

  @Test("plane bounds and original support are checked independently")
  func sourceSupport() throws {
    let original = try source()
    let geometry = try MedicalImageGeometry(source: original)
    let plane = try MedicalPlanePrescription.radiological(.axial, firstCenter: .init(x: -2, y: -2, z: 0),
        columns: 8, rows: 8, columnSpacingMM: 1, rowSpacingMM: 1,
        coordinateSpaceIdentity: original.coordinateSpaceIdentity, convention: original.convention)
    #expect(throws: MedicalImageGeometryRefusal.outsideSource) {
      try geometry.centerPlaneLocation(at: .zero, in: plane)
    }
    #expect(throws: MedicalImageGeometryRefusal.outsidePlane) {
      try geometry.centerPlaneLocation(at: .init(x: 7.5, y: 0), in: plane)
    }
    let location = try geometry.centerPlaneLocation(at: .init(x: 1.5, y: 1.5), in: plane)
    #expect(location.position == (try FinitePoint3D(x: -0.5, y: -0.5, z: 0)))
    #expect(throws: MedicalImageGeometryRefusal.outsideSource) {
      try geometry.centerPlaneLocation(at: .init(x: 3.5, y: 2), in: plane)
    }
  }

  @Test("slab centre navigation is explicit while projected distance picks refuse")
  func slabDepth() throws {
    let original = try source()
    let geometry = try MedicalImageGeometry(source: original)
    let plane = try MedicalReferencePlaneStack(source: original, orientation: .axial, sampling: sampling()).prescription(at: 0)
    for mode in [MedicalReformatMode.maximumIntensity, .minimumIntensity, .averageIntensity] {
      let slab = try MedicalSlabPrescription(mode: mode, thicknessMM: 2, maximumSampleSpacingMM: 1, maximumSamples: 3)
      #expect(throws: MedicalImageGeometryRefusal.ambiguousProjectionDepth) {
        try geometry.measurementLocation(at: .zero, in: plane, slab: slab)
      }
      #expect(try geometry.centerPlaneLocation(at: .zero, in: plane).position.z == 0)
    }
    let slice = try MedicalSlabPrescription(mode: .slice, thicknessMM: 0, maximumSampleSpacingMM: 1, maximumSamples: 1)
    #expect(try geometry.measurementLocation(at: .zero, in: plane, slab: slice).position.z == 0)
  }

  @Test("crosshair reference selection respects anatomical axes and outer voxel support")
  func referenceSelection() throws {
    let original = try source(dimensions: .init(x: 4, y: 4, z: 3))
    let geometry = try MedicalImageGeometry(source: original)
    let axial = try MedicalReferencePlaneStack(source: original, orientation: .axial, sampling: sampling())
    let location = try geometry.centerPlaneLocation(at: .init(x: 1, y: 2), in: axial.prescription(at: 1))
    let expected: [(MedicalReferenceOrientation, Int)] = [(.axial, 1), (.coronal, 2), (.sagittal, 2)]
    for (orientation, index) in expected {
      let stack = try MedicalReferencePlaneStack(source: original, orientation: orientation, sampling: sampling())
      #expect(try geometry.nearestPlaneIndex(to: location, in: stack) == index)
    }
    let edge = try geometry.centerPlaneLocation(at: .init(x: -0.5, y: 0), in: axial.prescription(at: 0))
    let sagittal = try MedicalReferencePlaneStack(source: original, orientation: .sagittal, sampling: sampling())
    #expect(try geometry.nearestPlaneIndex(to: edge, in: sagittal) == 3)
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
