// SPDX-License-Identifier: MIT

import Testing
import VoxeliaCore
import VoxeliaImaging
import VoxeliaMedical
import VoxeliaSpatial
import VoxeliaStorage

@MainActor
@Suite("Medical authored source-coordinate admission")
struct MedicalAuthoredLocationsTests {
  @Test("anisotropic reflected positions retain exact order and feed the existing centerline")
  func exactGeometry() throws {
    for reflected in [false, true] {
      let source = try source(reflected: reflected)
      let geometry = try MedicalImageGeometry(source: source)
      let sign = reflected ? -1.0 : 1.0
      let points = try [FinitePoint3D(x: 10, y: 20, z: 30),
        .init(x: 10 + sign * 2, y: 20, z: 30), .init(x: 10 + sign * 2, y: 23, z: 30)]
      let locations = try admit(points, geometry)
      #expect(locations.map(\.position) == points)
      #expect(locations.allSatisfy { $0.sourceFieldIdentity == source.field.fieldIdentity
        && $0.coordinateSpaceIdentity == source.coordinateSpaceIdentity && $0.convention == source.convention })
      let line = try MedicalCenterline(source: source, locations: locations, maximumPointCount: 3)
      #expect(line.path.length == 5 && line.path.points == points)
      let comparison = try points.map { point in
        let plane = try MedicalPlanePrescription.radiological(.axial, firstCenter: point,
          columns: 1, rows: 1, columnSpacingMM: 1, rowSpacingMM: 1,
          coordinateSpaceIdentity: source.coordinateSpaceIdentity, convention: source.convention)
        return try geometry.centerPlaneLocation(at: .zero, in: plane)
      }
      #expect(locations == comparison)
      #expect(try MedicalCenterline(source: source, locations: comparison, maximumPointCount: 3) == line)
      for _ in 0..<100 { #expect(try admit(points, geometry, maximum: 1000) == locations) }
    }
  }

  @Test("drafts, duplicate positions and non-centre coordinates are preserved without invented geometry")
  func draftsAndSupport() throws {
    let geometry = try MedicalImageGeometry(source: source())
    #expect(try admit([], geometry).isEmpty)
    let middle = try FinitePoint3D(x: 10.25, y: 20.5, z: 31)
    #expect(try admit([middle, middle], geometry).map(\.position) == [middle, middle])
    // Source sample centres span [10,14] x [20,26] x [30,38], and
    // half-voxel support is [9,15] x [18.5,27.5] x [28,40].
    for point in [try FinitePoint3D(x: 9.25, y: 18.75, z: 28.25),
                  try .init(x: 14.75, y: 27.25, z: 39.75)] {
      #expect(try admit([point], geometry).first?.position == point)
    }
    for point in [try FinitePoint3D(x: 8.75, y: 20, z: 30),
                  try .init(x: 10, y: 28, z: 30), try .init(x: 10, y: 20, z: 40.25)] {
      #expect(throws: MedicalImageGeometryRefusal.outsideSource) {
        try admit([middle, point, middle], geometry)
      }
    }
  }

  @Test("oblique world coordinates retain their physical values and calibrated path length")
  func obliqueCoordinates() throws {
    let source = try source(oblique: true), geometry = try MedicalImageGeometry(source: source)
    // Axes (0.6,0.8,0) and (-0.8,0.6,0) are orthogonal. Moving two
    // millimetres along the first then three along the second has length five.
    let points = try [FinitePoint3D(x: 10, y: 20, z: 30),
      .init(x: 11.2, y: 21.6, z: 30), .init(x: 8.8, y: 23.4, z: 30)]
    let locations = try admit(points, geometry)
    #expect(locations.map(\.position) == points)
    let line = try MedicalCenterline(source: source, locations: locations, maximumPointCount: 3)
    #expect(abs(line.path.length - 5) < 1e-13)
    #expect(throws: MedicalImageGeometryRefusal.outsideSource) {
      try admit([.init(x: 20, y: 20, z: 30)], geometry)
    }
  }

  @Test("full convention and source-space mismatches refuse even empty drafts")
  func spatialBinding() throws {
    let source = try source(), geometry = try MedicalImageGeometry(source: source)
    let point = try FinitePoint3D(x: 10, y: 20, z: 30)
    let changed = try MedicalCoordinateConvention(identifier: source.convention.identifier,
      positiveX: .right, positiveY: .posterior, positiveZ: .superior)
    for points in [[], [point]] {
      #expect(throws: MedicalReformatRefusal.coordinateSpaceMismatch) {
        try geometry.authoredLocations(at: points, coordinateSpaceIdentity: identity(8),
          convention: source.convention, maximumPointCount: 3)
      }
      #expect(throws: MedicalReformatRefusal.coordinateConventionMismatch) {
        try geometry.authoredLocations(at: points, coordinateSpaceIdentity: source.coordinateSpaceIdentity,
          convention: changed, maximumPointCount: 3)
      }
    }
    let locations = try admit([point, .init(x: 12, y: 20, z: 30)], geometry)
    #expect(throws: MedicalImageGeometryRefusal.sourceMismatch) {
      try MedicalCenterline(source: self.source(tag: 9), locations: locations, maximumPointCount: 3)
    }
  }

  @Test("point ceiling and cancellation are enforced before a draft can escape")
  func boundedCancellation() async throws {
    let geometry = try MedicalImageGeometry(source: source())
    let point = try FinitePoint3D(x: 10, y: 20, z: 30)
    for maximum in [0, -1, Int.min] {
      #expect(throws: SpatialPathRefusal.invalidLimit) { try admit([], geometry, maximum: maximum) }
    }
    #expect(throws: SpatialPathRefusal.pointLimitExceeded) { try admit([point, point], geometry, maximum: 1) }
    #expect(try admit(Array(repeating: point, count: 4096), geometry, maximum: 4096).count == 4096)
    for points in [[], [point], Array(repeating: point, count: 4096)] {
      let work = Task { @MainActor in try admit(points, geometry, maximum: 4096) }
      work.cancel()
      await #expect(throws: CancellationError.self) { try await work.value }
    }
  }

  private func admit(_ points: [FinitePoint3D], _ geometry: MedicalImageGeometry, maximum: Int = 3) throws
    -> [MedicalImageLocation] {
    try geometry.authoredLocations(at: points, coordinateSpaceIdentity: geometry.coordinateSpaceIdentity,
      convention: geometry.convention, maximumPointCount: maximum)
  }

  private func identity(_ tag: UInt8) throws -> VoxeliaOpaqueIdentity {
    .init(domain: try .init("voxelia.validation.authored-locations.v1"), canonicalPayload: [tag])
  }

  private func source(tag: UInt8 = 1, reflected: Bool = false, oblique: Bool = false) throws -> MedicalReformatSource {
    let dimensions = try VolumeDimensions(x: 3, y: 3, z: 3)
    let bytes = Array(repeating: UInt8(0), count: 54)
    let calibration = try LinearCalibration(slope: 1, intercept: 0)
    let volume = try NativeScalarVolume(storage: ImmutableByteStorage(copying: bytes,
      budget: .init(maximumBytes: bytes.count)), layout: .init(dimensions: dimensions,
        encoding: .unsignedInteger16, components: [.scalar]), byteOrder: .littleEndian,
      significantBits: .fullWidth(for: .unsignedInteger16), calibration: calibration,
      polarity: .lowValuesDark, geometry: .init(dimensions: dimensions, origin: .init(x: 10, y: 20, z: 30),
        xDirection: .init(x: oblique ? 0.6 : (reflected ? -1 : 1), y: oblique ? 0.8 : 0, z: 0),
        yDirection: .init(x: oblique ? -0.8 : 0, y: oblique ? 0.6 : 1, z: 0), zDirection: .init(x: 0, y: 0, z: 1),
        spacing: .init(x: 2, y: 3, z: 4)), sourceIdentity: identity(tag))
    let domain = try ScalarValueDomainDescriptor(identity: .init(opaqueIdentity: identity(3)), unit: nil, provenance: nil)
    return try .init(field: .init(sourceVolume: volume), coordinateSpaceIdentity: identity(4),
      convention: .leftPosteriorSuperior,
      valuePipeline: .init(inputDomain: domain, outputDomain: domain, transform: .affine(.init(calibration))))
  }
}
