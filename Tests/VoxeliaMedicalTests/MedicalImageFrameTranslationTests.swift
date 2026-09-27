// SPDX-License-Identifier: MIT
import Testing
import VoxeliaCore
import VoxeliaSpatial
@testable import VoxeliaMedical

@Suite("Source-bound whole-object translation")
struct MedicalImageFrameTranslationTests {
  @Test("translation preserves all offsets, identity and anisotropic metric length")
  func offsets() throws {
    let geometry = try geometry()
    let points = try [(0.0, 0.0), (1, 0), (1, 1)].map {
      try geometry.location(at: .init(x: $0.0, y: $0.1))
    }
    let moved = try geometry.translated(points, from: points[0],
      to: geometry.location(at: .init(x: 0.5, y: 1)), maximumPointCount: 3)
    #expect(moved.map(\.pixel) == (try [FinitePoint2D(x: 0.5, y: 1),
      .init(x: 1.5, y: 1), .init(x: 1.5, y: 2)]))
    #expect(moved.allSatisfy { $0.sourceFrameIdentity == geometry.sourceFrameIdentity
      && $0.geometryIdentity == geometry.contentIdentity })
    #expect(try geometry.polylineLength(through: moved, maximumPointCount: 3, standardUncertaintyMM: 0.2)
      == geometry.polylineLength(through: points, maximumPointCount: 3, standardUncertaintyMM: 0.2))
    #expect(try geometry.translated(points, from: points[0], to: points[0], maximumPointCount: 3) == points)
  }

  @Test("graphical translation needs no metric and rejects an off-image group without clamping")
  func bounds() throws {
    let geometry = try geometry(calibrated: false)
    let start = try geometry.location(at: .zero), end = try geometry.location(at: .init(x: 1, y: 1))
    #expect(try geometry.translated([start], from: start, to: end, maximumPointCount: 1) == [end])
    let edge = try geometry.location(at: .init(x: 3, y: 3))
    #expect(throws: MedicalImageFrameRefusal.outsideImage) {
      try geometry.translated([start, edge], from: start, to: end, maximumPointCount: 2)
    }
    #expect(edge.pixel == (try .init(x: 3, y: 3)))
  }

  @Test("foreign anchors, controls and calibration identities refuse before publication")
  func authority() throws {
    let geometry = try geometry(), foreign = try self.geometry(identity: 2)
    let altered = try self.geometry(calibrated: false)
    let local = try geometry.location(at: .zero)
    for other in [try foreign.location(at: .zero), try altered.location(at: .zero)] {
      #expect(throws: MedicalImageFrameRefusal.sourceMismatch) {
        try geometry.translated([other], from: local, to: local, maximumPointCount: 1)
      }
      #expect(throws: MedicalImageFrameRefusal.sourceMismatch) {
        try geometry.translated([local], from: other, to: local, maximumPointCount: 1)
      }
      #expect(throws: MedicalImageFrameRefusal.sourceMismatch) {
        try geometry.translated([local], from: local, to: other, maximumPointCount: 1)
      }
    }
    #expect(throws: SpatialPathRefusal.invalidLimit) {
      try geometry.translated([local], from: local, to: local, maximumPointCount: 0)
    }
    #expect(throws: SpatialPathRefusal.insufficientPoints) {
      try geometry.translated([], from: local, to: local, maximumPointCount: 1)
    }
    #expect(throws: SpatialPathRefusal.pointLimitExceeded) {
      try geometry.translated([local, local], from: local, to: local, maximumPointCount: 1)
    }
  }

  @MainActor @Test("cancelled translation returns no candidate")
  func cancellation() async throws {
    let geometry = try geometry(), point = try geometry.location(at: .zero)
    let task = Task { try geometry.translated([point], from: point, to: point, maximumPointCount: 1) }
    task.cancel()
    await #expect(throws: CancellationError.self) { try await task.value }
  }

  private func geometry(identity: UInt8 = 1, calibrated: Bool = true) throws -> MedicalImageFrameGeometry {
    let identity = VoxeliaOpaqueIdentity(domain: try .init("voxelia.test.frame-translation.v1"), canonicalPayload: [identity])
    let frame = try CartesianFrame3D(origin: .init(x: 0, y: 0, z: 0),
      xAxis: .init(x: 1, y: 0, z: 0), yAxis: .init(x: 0, y: 1, z: 0), zAxis: .init(x: 0, y: 0, z: 1))
    return try MedicalImageFrameGeometry(frameIdentity: identity.digest,
      grid: .init(frame: frame, columns: 4, rows: 4, columnSpacing: 1, rowSpacing: 1),
      pixelSpacing: calibrated ? .init(rowMillimetres: 2, columnMillimetres: 1, calibration: .sourceDeclared) : nil,
      patientPlane: nil, coordinateSpaceIdentity: nil)
  }
}
