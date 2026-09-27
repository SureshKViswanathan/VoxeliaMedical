// SPDX-License-Identifier: MIT
import Testing
import VoxeliaCore
import VoxeliaImaging
import VoxeliaSpatial
import VoxeliaStorage
@testable import VoxeliaMedical

struct MedicalImageFrameMaskTranslationTests {
  @Test("translated membership retains frame identity and calibrated area")
  func translation() throws {
    for calibrated in [false, true] {
      let source = try source(calibrated: calibrated)
      let mask = try MedicalImageFrameMask(geometry: source.geometry,
        membership: .init(columns: 3, rows: 3,
          packedBits: .init(copying: [16, 0], budget: .init(maximumBytes: 2))))
      let moved = try mask.translated(columns: 1, rows: -1, geometry: source.geometry,
        maximumPixelCount: 9, maximumMaskBytes: 2)
      #expect(try moved.membership.contains(column: 2, row: 0))
      #expect(moved.membership.selectedPixelCount == 1)
      #expect(moved.sourceFrameIdentity == mask.sourceFrameIdentity)
      #expect(moved.geometryIdentity == mask.geometryIdentity)
      if calibrated {
        #expect(try moved.region(source: source).area(standardUncertaintySquareMM: 0).measurement.value == 6)
      } else {
        #expect(throws: MedicalImageFrameRefusal.metricGeometryUnavailable) {
          try moved.region(source: source).area(standardUncertaintySquareMM: 0)
        }
      }
    }
  }

  @Test("foreign frames and changed geometry cannot acquire mask authority even for no movement")
  func ownership() throws {
    let source = try source()
    let mask = try MedicalImageFrameMask.empty(geometry: source.geometry, maximumMaskBytes: 2)
    for foreign in [try self.source(identity: 2), try self.source(calibrated: true)] {
      #expect(throws: MedicalImageFrameRefusal.sourceMismatch) {
        try mask.translated(columns: 0, rows: 0, geometry: foreign.geometry,
          maximumPixelCount: 9, maximumMaskBytes: 2)
      }
    }
  }

  @Test("clipping and exhausted budgets refuse a candidate without altering membership")
  func refusals() throws {
    let source = try source()
    let mask = try MedicalImageFrameMask(geometry: source.geometry,
      membership: .init(columns: 3, rows: 3,
        packedBits: .init(copying: [16, 0], budget: .init(maximumBytes: 2))))
    #expect(throws: PlanarVoxelBrushError.invalidParameters) {
      try mask.translated(columns: 2, rows: 0, geometry: source.geometry,
        maximumPixelCount: 9, maximumMaskBytes: 2)
    }
    #expect(throws: PlanarVoxelBrushError.workLimitExceeded) {
      try mask.translated(columns: 1, rows: 0, geometry: source.geometry,
        maximumPixelCount: 8, maximumMaskBytes: 2)
    }
    #expect(throws: StorageContractError.self) {
      try mask.translated(columns: 1, rows: 0, geometry: source.geometry,
        maximumPixelCount: 9, maximumMaskBytes: 1)
    }
    #expect(try mask.membership.contains(column: 1, row: 1))
    #expect(mask.membership.selectedPixelCount == 1)
  }

  @MainActor @Test("cancelled source-bound translation returns no candidate")
  func cancellation() async throws {
    let source = try source()
    let mask = try MedicalImageFrameMask.empty(geometry: source.geometry, maximumMaskBytes: 2)
    let task = Task {
      try mask.translated(columns: 1, rows: 0, geometry: source.geometry,
        maximumPixelCount: 9, maximumMaskBytes: 2)
    }
    task.cancel()
    await #expect(throws: CancellationError.self) { try await task.value }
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
