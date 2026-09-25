// SPDX-License-Identifier: MIT
import Foundation
import Testing
import VoxeliaCore
import VoxeliaImaging
import VoxeliaMedical
import VoxeliaSpatial
import VoxeliaStorage

@Suite("Source-bound continuous frame raster")
struct MedicalContinuousImageFrameTests {
  @Test("rotation preserves source locations and applies the interpreted scalar pipeline once")
  func sampling() throws {
    let source = try source()
    let base = try MedicalImageFrameViewport(source: source, columns: 9, rows: 9)
    let viewport = try MedicalContinuousImageFrameViewport(source: source, base: base, angleRadians: .pi / 4)
    let plan = try MedicalContinuousImageFramePlan(source: source, viewport: viewport,
      interpolation: .linear, maximumRowCount: 9)
    #expect(viewport.sourceGeometry.pixelSpacing == nil && viewport.sourceGeometry.patientPlane == nil)
    let centre = try viewport.location(at: .init(x: 4, y: 4))
    #expect(centre.pixel == (try .init(x: 1, y: 1)))
    #expect(try viewport.project(centre) == .init(x: 4, y: 4))
    let samples = try ScalarSampling.execute(plan.request,
      budget: .init(maximumOutputBytes: 8192, maximumSampleCount: 81))
    #expect(abs(try #require(samples.samples[40]?.value) - 27) < 1e-10)
    var interiorCount = 0
    for row in 0..<9 {
      for column in 0..<9 {
        guard let point = try? viewport.location(at: .init(x: Double(column), y: Double(row))),
          point.pixel.x >= 0, point.pixel.x <= 2, point.pixel.y >= 0, point.pixel.y <= 2 else { continue }
        let actual = try #require(samples.samples[row * 9 + column]?.value)
        let expected = 2 * (point.pixel.x + 10 * point.pixel.y) + 5
        #expect(abs(actual - expected) < 1e-10)
        interiorCount += 1
      }
    }
    #expect(interiorCount > 5)
    #expect(throws: MedicalImageFrameRefusal.outsideImage) {
      try viewport.location(at: .init(x: -0.5, y: 9))
    }
  }

  @Test("zero angle keeps historical plan and source mismatch never becomes a valid raster")
  func identityAndAuthority() throws {
    let source = try source(), other = try self.source(identity: 9)
    let base = try MedicalImageFrameViewport(source: source, columns: 9, rows: 9)
    let viewport = try MedicalContinuousImageFrameViewport(source: source, base: base, angleRadians: 0)
    let plan = try MedicalContinuousImageFramePlan(source: source, viewport: viewport,
      interpolation: .nearest, maximumRowCount: 9)
    let original = try MedicalImageFramePlan(source: source, viewport: base, interpolation: .nearest)
    #expect(viewport.contentIdentity == base.contentIdentity && plan.contentIdentity == original.contentIdentity)
    #expect(plan.request.contentIdentity == original.request.contentIdentity)
    #expect(throws: MedicalImageFrameRefusal.sourceMismatch) {
      try MedicalContinuousImageFrameViewport(source: other, base: base, angleRadians: 0.3)
    }
    #expect(throws: MedicalImageFrameRefusal.sourceMismatch) {
      try MedicalContinuousImageFramePlan(source: other, viewport: viewport,
        interpolation: .nearest, maximumRowCount: 9)
    }
    #expect(throws: MedicalImageFrameRefusal.sourceMismatch) {
      try viewport.project(other.geometry.location(at: .init(x: 1, y: 1)))
    }
    #expect(throws: ScalarSamplingGeometryRefusal.rowLimitExceeded) {
      try MedicalContinuousImageFramePlan(source: source, viewport: viewport,
        interpolation: .nearest, maximumRowCount: 8)
    }
  }

  @Test("continuous raster presentation retains integrality and source checks")
  func presentation() throws {
    let source = try source()
    let base = try MedicalImageFrameViewport(source: source, columns: 9, rows: 9)
    let viewport = try MedicalContinuousImageFrameViewport(source: source, base: base, angleRadians: 0.7)
    let display = try MedicalPlanePresentation(source: source,
      pipeline: .init(mapping: .window(.init(centre: 25, width: 50, function: .linearExact))),
      inputContract: .integralSourceSamples)
    let linear = try MedicalContinuousImageFramePlan(source: source, viewport: viewport,
      interpolation: .linear, maximumRowCount: 9)
    #expect(throws: MedicalPlanePresentationRefusal.integralReformatInputUnproven) {
      try display.resolve(for: linear, response: .uncalibratedGrayscale(.linearSRGB))
    }
    let nearest = try MedicalContinuousImageFramePlan(source: source, viewport: viewport,
      interpolation: .nearest, maximumRowCount: 9)
    #expect(try display.resolve(for: nearest, response: .uncalibratedGrayscale(.linearSRGB)).planIdentity
      == nearest.contentIdentity)
  }

  @Test("oblique anatomical labels use physical spacing and retain missing-evidence states")
  func orientation() throws {
    let patient = try MedicalPatientImagePlane(frame: .init(origin: .init(x: 0, y: 0, z: 0),
      xAxis: .init(x: 1, y: 0, z: 0), yAxis: .init(x: 0, y: 1, z: 0),
      zAxis: .init(x: 0, y: 0, z: 1)), convention: .leftPosteriorSuperior)
    let spacing = try MedicalImagePixelSpacing(rowMillimetres: 2, columnMillimetres: 1,
      calibration: .sourceDeclared)
    let source = try source(spacing: spacing, patient: patient)
    let base = try MedicalImageFrameViewport(source: source, columns: 9, rows: 9)
    let rotated = try MedicalContinuousImageFrameViewport(source: source, base: base, angleRadians: .pi / 6)
    let labels = try #require(try rotated.edgeLabels())
    #expect(labels.right.directions == [.left, .anterior])
    #expect(labels.bottom.directions == [.posterior, .left])
    let uncalibrated = try self.source(patient: patient)
    let otherBase = try MedicalImageFrameViewport(source: uncalibrated, columns: 9, rows: 9)
    let oblique = try MedicalContinuousImageFrameViewport(source: uncalibrated, base: otherBase,
      angleRadians: .pi / 6)
    #expect(try oblique.edgeLabels() == nil)
    let unchanged = try MedicalContinuousImageFrameViewport(source: uncalibrated, base: otherBase,
      angleRadians: 0, translation: .init(x: 12, y: -3))
    #expect(try unchanged.edgeLabels() == uncalibrated.geometry.edgeLabels(in: otherBase))
    let absent = try self.source(spacing: spacing)
    let absentBase = try MedicalImageFrameViewport(source: absent, columns: 9, rows: 9)
    #expect(try MedicalContinuousImageFrameViewport(source: absent, base: absentBase,
      angleRadians: .pi / 6).edgeLabels() == nil)
  }

  private func source(identity: UInt8 = 1, spacing: MedicalImagePixelSpacing? = nil,
    patient: MedicalPatientImagePlane? = nil) throws -> MedicalImageFrameSource {
    let domain = try VoxeliaDigestDomain("voxelia.validation.continuous-frame.v1")
    let id = VoxeliaOpaqueIdentity(domain: domain, canonicalPayload: [identity])
    let dimensions = try VolumeDimensions(x: 3, y: 3, z: 1)
    let bytes: [UInt8] = [0, 1, 2, 10, 11, 12, 20, 21, 22]
    let volume = try NativeScalarVolume(storage: ImmutableByteStorage(copying: bytes,
      budget: .init(maximumBytes: 9)),
      layout: .init(dimensions: dimensions, encoding: .unsignedInteger8, components: [.scalar]),
      byteOrder: .littleEndian, significantBits: .fullWidth(for: .unsignedInteger8),
      calibration: .init(slope: 1, intercept: 0), polarity: .lowValuesDark,
      geometry: .init(dimensions: dimensions, origin: .init(x: 0, y: 0, z: 0),
        xDirection: .init(x: 1, y: 0, z: 0), yDirection: .init(x: 0, y: 1, z: 0),
        zDirection: .init(x: 0, y: 0, z: 1), spacing: .init(x: 1, y: 1, z: 1)), sourceIdentity: id)
    let values = try ScalarValueDomainDescriptor(identity: .init(opaqueIdentity: id), unit: nil, provenance: nil)
    return try .init(frame: .init(identity: id,
      plane: .init(field: .init(sourceVolume: volume), zIndex: 0)),
      valuePipeline: .init(inputDomain: values, outputDomain: values, transform: .affine(.init(scale: 2, offset: 5))),
      displayPixelAspectRatio: 2, pixelSpacing: spacing, patientPlane: patient)
  }
}
