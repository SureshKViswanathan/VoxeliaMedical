// SPDX-License-Identifier: MIT
import Testing
import VoxeliaCore
import VoxeliaImaging
import VoxeliaSpatial
import VoxeliaStorage
@testable import VoxeliaMedical

struct MedicalPlaneRegionProjectionTests {
  @Test("projected ellipse preserves source binding without inventing metric calibration")
  func projection() throws {
    for calibrated in [false, true] {
      let source = try source(calibrated: calibrated), viewport = try viewport(source)
      let region = try MedicalPlaneRegion(source: source,
        shape: .ellipse(center: .init(x: 1, y: 1), radiusColumn: 0.8, radiusRow: 0.4))
      let centre = try viewport.project(source.geometry.location(at: .init(x: 1, y: 1)))
      let projection = try region.projected(in: viewport, maximumPointCount: 4)
      guard case .ellipse(let affine) = projection else {
        Issue.record("Ellipse primitive was replaced"); return
      }
      let origin = try affine.transform(FinitePoint3D(x: 0, y: 0, z: 0))
      #expect(abs(origin.x - centre.x) < 1e-10)
      #expect(abs(origin.y - centre.y) < 1e-10)
      #expect(try region.intersects(.init(first: centre, second: centre),
        viewport: viewport, maximumPointCount: 4))
      if !calibrated {
        #expect(throws: MedicalImageFrameRefusal.metricGeometryUnavailable) {
          try region.area(standardUncertaintySquareMM: 0)
        }
      }
    }
  }

  @Test("foreign frame and calibration refuse before projection or an early query hit")
  func ownership() throws {
    let local = try source(), viewport = try viewport(local)
    let query = try PlanarRectangleQuery(first: .init(x: -100, y: -100), second: .init(x: 100, y: 100))
    for foreign in [try source(identity: 2), try source(calibrated: true)] {
      let region = try MedicalPlaneRegion(source: foreign,
        shape: .ellipse(center: .init(x: 1, y: 1), radiusColumn: 0.8, radiusRow: 0.4))
      #expect(throws: MedicalImageFrameRefusal.sourceMismatch) {
        try region.projected(in: viewport, maximumPointCount: 4)
      }
      #expect(throws: MedicalImageFrameRefusal.sourceMismatch) {
        try region.intersects(query, viewport: viewport, maximumPointCount: 4)
      }
    }
  }

  @Test("projection admits bounded work and cancellation")
  @MainActor func cancellationAndBudget() async throws {
    let source = try source(), viewport = try viewport(source)
    let region = try MedicalPlaneRegion(source: source,
      shape: .ellipse(center: .init(x: 1, y: 1), radiusColumn: 0.8, radiusRow: 0.4))
    #expect(throws: PlanarRegionProjectionError.pointLimitExceeded) {
      try region.projected(in: viewport, maximumPointCount: 3)
    }
    let task = Task { try region.projected(in: viewport, maximumPointCount: 4) }
    task.cancel()
    await #expect(throws: CancellationError.self) { try await task.value }
    let queryTask = Task {
      try region.intersects(.init(first: .zero, second: .zero), viewport: viewport, maximumPointCount: 4)
    }
    queryTask.cancel()
    await #expect(throws: CancellationError.self) { try await queryTask.value }
    let mask = try MedicalImageFrameMask.empty(geometry: source.geometry, maximumMaskBytes: 2)
    let maskRegion = try mask.region(source: source)
    #expect(throws: PlanarRegionProjectionError.maskRequiresMembership) {
      try maskRegion.projected(in: viewport, maximumPointCount: 4)
    }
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
