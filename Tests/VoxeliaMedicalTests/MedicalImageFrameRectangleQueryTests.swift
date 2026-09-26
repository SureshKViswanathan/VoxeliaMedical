// SPDX-License-Identifier: MIT
import Testing
import VoxeliaCore
import VoxeliaImaging
import VoxeliaSpatial
import VoxeliaStorage
@testable import VoxeliaMedical

struct MedicalImageFrameRectangleQueryTests {
  @Test("path and mask queries do not invent metric evidence")
  func membership() throws {
    for calibrated in [false, true] {
      let source = try source(calibrated: calibrated), viewport = try viewport(source)
      let location = try source.geometry.location(at: .init(x: 1, y: 1))
      let projected = try viewport.project(location)
      let query = try PlanarRectangleQuery(first: projected, second: projected)
      #expect(try viewport.intersects(query, locations: [location], closed: false, maximumPointCount: 1))
      let mask = try MedicalImageFrameMask(geometry: source.geometry,
        membership: .init(columns: 3, rows: 3,
          packedBits: .init(copying: [16, 0], budget: .init(maximumBytes: 2))))
      #expect(try mask.intersects(query, viewport: viewport, maximumPixelCount: 9, maximumRunCount: 1))
      let blank = try viewport.project(source.geometry.location(at: .zero))
      #expect(try mask.intersects(.init(first: blank, second: blank), viewport: viewport,
        maximumPixelCount: 9, maximumRunCount: 1) == false)
    }
  }

  @Test("foreign frame and calibration are rejected even after an early contained vertex")
  func sourceBinding() throws {
    let source = try source(), viewport = try viewport(source)
    let local = try source.geometry.location(at: .zero)
    let point = try viewport.project(local)
    let query = try PlanarRectangleQuery(first: point, second: point)
    for foreign in [try self.source(identity: 2), try self.source(calibrated: true)] {
      let other = try foreign.geometry.location(at: .zero)
      #expect(throws: MedicalImageFrameRefusal.sourceMismatch) {
        try viewport.intersects(query, locations: [local, other], closed: false, maximumPointCount: 2)
      }
      let mask = try MedicalImageFrameMask.empty(geometry: foreign.geometry, maximumMaskBytes: 2)
      #expect(throws: MedicalImageFrameRefusal.sourceMismatch) {
        try mask.intersects(query, viewport: viewport, maximumPixelCount: 9, maximumRunCount: 0)
      }
    }
  }

  @Test("point work is admitted before projection and cancellation precedes empty queries")
  @MainActor func limitsAndCancellation() async throws {
    let source = try source(), viewport = try viewport(source)
    let point = try source.geometry.location(at: .zero)
    let query = try PlanarRectangleQuery(first: .zero, second: .zero)
    #expect(throws: PlanarRectangleQueryError.pointLimitExceeded) {
      try viewport.intersects(query, locations: [point, point], closed: false, maximumPointCount: 1)
    }
    let task = Task {
      return try viewport.intersects(query, locations: [], closed: false, maximumPointCount: 1)
    }
    task.cancel()
    await #expect(throws: CancellationError.self) { try await task.value }
  }

  private func viewport(_ source: MedicalImageFrameSource) throws -> MedicalContinuousImageFrameViewport {
    try .init(source: source, base: .init(source: source, columns: 30, rows: 20,
      magnification: 1.2, reflectColumns: true), angleRadians: .pi / 6,
      translation: .init(x: 2, y: -1))
  }

  private func source(identity: UInt8 = 1, calibrated: Bool = false) throws -> MedicalImageFrameSource {
    let id = VoxeliaOpaqueIdentity(domain: try .init("voxelia.test.frame-editing.v1"), canonicalPayload: [identity])
    let dimensions = try VolumeDimensions(x: 3, y: 3, z: 1)
    let volume = try NativeScalarVolume(storage: ImmutableByteStorage(copying: [0, 1, 2, 3, 4, 5, 6, 7, 8],
      budget: .init(maximumBytes: 9)),
      layout: .init(dimensions: dimensions, encoding: .unsignedInteger8, components: [.scalar]),
      byteOrder: .littleEndian, significantBits: .fullWidth(for: .unsignedInteger8),
      calibration: .init(slope: 1, intercept: 0), polarity: .lowValuesDark,
      geometry: .init(dimensions: dimensions, origin: .init(x: 0, y: 0, z: 0),
        xDirection: .init(x: 1, y: 0, z: 0), yDirection: .init(x: 0, y: 1, z: 0),
        zDirection: .init(x: 0, y: 0, z: 1), spacing: .init(x: 1, y: 1, z: 1)), sourceIdentity: id)
    let values = try ScalarValueDomainDescriptor(identity: .init(opaqueIdentity: id), unit: nil, provenance: nil)
    return try .init(frame: .init(identity: id, plane: .init(field: .init(sourceVolume: volume), zIndex: 0)),
      valuePipeline: .init(inputDomain: values, outputDomain: values, transform: .affine(.init(scale: 1, offset: 0))),
      displayPixelAspectRatio: 1,
      pixelSpacing: calibrated ? .init(rowMillimetres: 2, columnMillimetres: 3, calibration: .sourceDeclared) : nil,
      patientPlane: nil)
  }
}
