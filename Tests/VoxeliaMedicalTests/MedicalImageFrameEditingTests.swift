// SPDX-License-Identifier: MIT
import Testing
import VoxeliaCore
import VoxeliaImaging
import VoxeliaSpatial
import VoxeliaStorage
@testable import VoxeliaMedical

@Suite("Original-frame brush and contour editing")
struct MedicalImageFrameEditingTests {
  @Test("brush membership binds to the original frame and uses counted-pixel metric area")
  func brush() throws {
    let source = try source(calibrated: true)
    let empty = try MedicalImageFrameMask.empty(geometry: source.geometry, maximumMaskBytes: 2)
    let painted = try paint(empty, source, [(0, 0), (2, 2)])
    #expect(painted.membership.selectedPixelCount == 3 && empty.membership.selectedPixelCount == 0)
    let region = try painted.region(source: source)
    let area = try region.area(standardUncertaintySquareMM: 0.5)
    #expect(area.measurement.value == 18 && area.measurement.standardUncertainty == 0.5)
    #expect(area.calibration == .sourceDeclared)
    let erased = try paint(painted, source, [(1, 1)], included: false)
    #expect(erased.membership.selectedPixelCount == 2)
    #expect(erased.sourceFrameIdentity == source.geometry.sourceFrameIdentity)
    let unknown = try self.source()
    let unknownMask = try paint(.empty(geometry: unknown.geometry, maximumMaskBytes: 2), unknown, [(1, 1)])
    #expect(unknownMask.membership.selectedPixelCount == 1)
    #expect(throws: MedicalImageFrameRefusal.metricGeometryUnavailable) {
      try unknownMask.region(source: unknown).area(standardUncertaintySquareMM: 0)
    }
  }

  @Test("foreign frames, changed calibration and mismatched dimensions cannot reuse mask authority")
  func brushAuthority() throws {
    let source = try source(), other = try self.source(identity: 2), calibrated = try self.source(calibrated: true)
    let mask = try MedicalImageFrameMask.empty(geometry: source.geometry, maximumMaskBytes: 2)
    for foreign in [other, calibrated] {
      #expect(throws: MedicalImageFrameRefusal.sourceMismatch) { try mask.region(source: foreign) }
      #expect(throws: MedicalImageFrameRefusal.sourceMismatch) { try paint(mask, foreign, [(1, 1)]) }
      #expect(throws: MedicalImageFrameRefusal.sourceMismatch) {
        try mask.applyingStroke(points: [foreign.geometry.location(at: .zero)], geometry: source.geometry,
          radiusPixels: 1, included: true, maximumPointCount: 1, maximumTests: 9,
          maximumEdits: 9, maximumScratchBytes: 4096, maximumMaskBytes: 2)
      }
    }
    #expect(throws: MedicalImageFrameRefusal.sourceMismatch) {
      try MedicalImageFrameMask(geometry: source.geometry,
        membership: .empty(columns: 1, rows: 1, budget: .init(maximumBytes: 1)))
    }
  }

  @Test("contour deformation uses the actual rotated viewport and preserves offscreen source controls")
  func contour() throws {
    let source = try source(), geometry = source.geometry
    let points = try [(0.0, 1.0), (2, 1)].map { try geometry.location(at: .init(x: $0.0, y: $0.1)) }
    let start = try geometry.location(at: .init(x: 1, y: 1))
    let end = try geometry.location(at: .init(x: 1, y: 1.25))
    for magnification in [1.0, 2.0] {
      let base = try MedicalImageFrameViewport(source: source, columns: 9, rows: 9, magnification: magnification)
      let moved = try geometry.deformed(points, in: base, from: start, to: end,
        radius: 3 * magnification, maximumSegmentLength: 1.5 * magnification, closed: false, maximumPointCount: 16)
      #expect(moved.contains { abs($0.pixel.x - 1) < 1e-8 && abs($0.pixel.y - 1.25) < 1e-8 })
      #expect(moved.first == points.first && moved.last == points.last)
      let oblique = try MedicalContinuousImageFrameViewport(source: source, base: base, angleRadians: .pi / 4)
      let rotated = try geometry.deformed(points, in: oblique, from: start, to: end,
        radius: 3 * magnification, maximumSegmentLength: 1.5 * magnification, closed: false, maximumPointCount: 16)
      #expect(rotated.contains { abs($0.pixel.x - 1) < 1e-8 && abs($0.pixel.y - 1.25) < 1e-8 })
      #expect(rotated.allSatisfy { $0.geometryIdentity == geometry.contentIdentity })
      #expect(try geometry.deformed(points, in: oblique, from: start, to: start,
        radius: 3, maximumSegmentLength: 1, closed: false, maximumPointCount: 16) == points)
    }
  }

  @Test("deformation rejects source mismatch, crossed contours and movement outside source bounds")
  func contourRefusal() throws {
    let source = try source(), geometry = source.geometry, other = try self.source(identity: 2)
    let base = try MedicalImageFrameViewport(source: source, columns: 9, rows: 9)
    let start = try geometry.location(at: .init(x: 1, y: 1))
    let points = try [(0.0, 0.0), (2, 2), (0, 2), (2, 0)].map {
      try geometry.location(at: .init(x: $0.0, y: $0.1))
    }
    #expect(throws: SpatialClippingError.invalidPolygon) {
      try geometry.deformed(points, in: base, from: start, to: start,
        radius: 3, maximumSegmentLength: 1, closed: true, maximumPointCount: 32)
    }
    #expect(throws: MedicalImageFrameRefusal.sourceMismatch) {
      try geometry.deformed(points, in: base, from: other.geometry.location(at: .zero), to: start,
        radius: 3, maximumSegmentLength: 1, closed: false, maximumPointCount: 32)
    }
    #expect(throws: MedicalImageFrameRefusal.outsideImage) {
      try geometry.deformed(points, in: base, from: start, to: geometry.location(at: .init(x: 2, y: 2)),
        radius: 100, maximumSegmentLength: 10, closed: false, maximumPointCount: 32)
    }
  }

  @MainActor @Test("cancelled original-frame edits return no candidate", arguments: [0, 1])
  func cancellation(kind: Int) async throws {
    let source = try source()
    let mask = try MedicalImageFrameMask.empty(geometry: source.geometry, maximumMaskBytes: 2)
    let viewport = try MedicalImageFrameViewport(source: source, columns: 9, rows: 9)
    let point = try source.geometry.location(at: .zero)
    let task = Task {
      if kind == 0 { _ = try paint(mask, source, [(0, 0)]) }
      else {
        _ = try source.geometry.deformed([point, source.geometry.location(at: .init(x: 1, y: 0))],
          in: viewport, from: point, to: point, radius: 1, maximumSegmentLength: 1,
          closed: false, maximumPointCount: 16)
      }
    }
    task.cancel()
    await #expect(throws: CancellationError.self) { try await task.value }
  }

  private func paint(_ mask: MedicalImageFrameMask, _ source: MedicalImageFrameSource,
    _ points: [(Double, Double)], included: Bool = true) throws -> MedicalImageFrameMask {
    try mask.applyingStroke(points: points.map { try source.geometry.location(at: .init(x: $0.0, y: $0.1)) },
      geometry: source.geometry, radiusPixels: 0.1, included: included, maximumPointCount: 16,
      maximumTests: 256, maximumEdits: 9, maximumScratchBytes: 4096, maximumMaskBytes: 2)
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
