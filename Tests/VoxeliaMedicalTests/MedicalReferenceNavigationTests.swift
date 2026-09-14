// SPDX-License-Identifier: MIT

import Testing
import VoxeliaCore
import VoxeliaImaging
import VoxeliaMedical
import VoxeliaSpatial
import VoxeliaStorage

@Suite("Source-bound reference-plane navigation")
struct MedicalReferenceNavigationTests {
  @Test("continuous source centre preserves anisotropy, translation and even dimensions")
  func continuousCenter() throws {
    let original = try source(dimensions: .init(x: 2, y: 4, z: 2),
      origin: .init(x: 10, y: -4, z: 7), spacing: .init(x: 2, y: 3, z: 5))
    let geometry = try MedicalImageGeometry(source: original)
    let center = try geometry.centerLocation()
    #expect(center.position == (try .init(x: 11, y: 0.5, z: 9.5)))
    #expect(center.sourceFieldIdentity == original.field.fieldIdentity)
    #expect(center.coordinateSpaceIdentity == original.coordinateSpaceIdentity)
    let stack = try MedicalReferencePlaneStack(source: original, orientation: .axial, sampling: sampling())
    let index = try geometry.nearestPlaneIndex(to: center, in: stack)
    #expect(index == 3)
    #expect(try geometry.project(center, onto: stack.prescription(at: index)).depthOffset != 0)
  }

  @Test("relocation changes depth without changing the projected lateral position")
  func relocate() throws {
    let original = try source(dimensions: .init(x: 4, y: 4, z: 4))
    let geometry = try MedicalImageGeometry(source: original)
    let center = try geometry.centerLocation()
    for orientation in MedicalReferenceOrientation.allCases {
      let stack = try MedicalReferencePlaneStack(source: original, orientation: orientation, sampling: sampling())
      for index in [0, stack.geometry.planeCount - 1] {
        let plane = try stack.prescription(at: index)
        let moved = try geometry.location(on: plane, preservingInPlanePositionOf: center)
        let projected = try geometry.project(moved, onto: plane)
        #expect(abs(projected.depthOffset) < 1e-12)
        #expect(projected.pixel == (try geometry.project(center, onto: plane).pixel))
        #expect(try geometry.nearestPlaneIndex(to: moved, in: stack) == index)
      }
    }
  }

  @Test("foreign locations and source-exterior plane projections refuse without clamping")
  func refusals() throws {
    let original = try source()
    let geometry = try MedicalImageGeometry(source: original)
    let stack = try MedicalReferencePlaneStack(source: original, orientation: .axial, sampling: sampling())
    let reference = try stack.prescription(at: 0)
    let center = try geometry.centerLocation()
    let foreign = try MedicalImageGeometry(source: source(sourceIdentifier: 8)).centerLocation()
    #expect(throws: MedicalImageGeometryRefusal.sourceMismatch) {
      try geometry.location(on: reference, preservingInPlanePositionOf: foreign)
    }
    let grid = reference.grid
    let translated = try CartesianFrame3D(origin: grid.frame.origin.adding(grid.frame.zAxis.vector.scaled(by: 100)),
      xAxis: grid.frame.xAxis, yAxis: grid.frame.yAxis, zAxis: grid.frame.zAxis)
    let outside = try MedicalPlanePrescription(grid: .init(frame: translated, columns: grid.columns, rows: grid.rows,
      columnSpacing: grid.columnSpacing, rowSpacing: grid.rowSpacing),
      coordinateSpaceIdentity: original.coordinateSpaceIdentity, convention: original.convention)
    #expect(throws: MedicalImageGeometryRefusal.outsideSource) {
      try geometry.location(on: outside, preservingInPlanePositionOf: center)
    }
    #expect(try geometry.centerLocation() == center)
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
