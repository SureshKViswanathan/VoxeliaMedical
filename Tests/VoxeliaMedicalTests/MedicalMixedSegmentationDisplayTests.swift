// SPDX-License-Identifier: MIT
import Testing
import VoxeliaCore
import VoxeliaImaging
import VoxeliaMedical
import VoxeliaRendering

struct MedicalMixedSegmentationDisplayTests {
  @Test("mixed order preserves independent meanings, assessment and exact values")
  func meaningAndOrder() throws {
    for meaning in [MedicalFractionalSegmentationMeaning.probability, .occupancy] {
      let fixture = try Fixture(meaning: meaning)
      let forward = try fixture.plan()
      let reverse = try fixture.plan(appearances: fixture.appearances.reversed())
      #expect(forward.order.entries == [.maskAppearance(0), .scalarLayer(0)])
      #expect(reverse.order.entries == [.scalarLayer(0), .maskAppearance(0)])
      #expect(forward.contentIdentity != reverse.contentIdentity)
      #expect(forward.retainedPayloadBytes == 5)
      #expect(try fixture.plan(bytes: 9).contentIdentity == forward.contentIdentity)
      for projection in MedicalSegmentationRasterProjection.allCases {
        let raster = try forward.raster(for: fixture.reformat(), binaryProjection: projection)
        #expect(raster.binary.projection == projection)
        #expect(raster.binary.assessments.first?.assessedVoxelCount == 3)
        #expect(raster.legends.first?.meaning == meaning && raster.legends.first?.maximum == 100)
        #expect(raster.legends.first?.assessedVoxelCount == 2)
        let layer = try #require(raster.scalarOverlays.layers.first)
        #expect(layer.depthOffset == 0)
        let sampler = try RenderScalarOverlaySampler(overlay: layer.overlay)
        guard case .assessed(let value) = try sampler.sample(atWorldPoint: .init(x: 1, y: 0, z: 0)) else {
          Issue.record("Missing assessed fraction"); continue
        }
        #expect(value.storedValue == 37 && abs(value.appearance.opacity - 0.185) < 1e-14)
        #expect(try sampler.sample(atWorldPoint: .init(x: 2, y: 0, z: 0)) == .unassessed)
      }
      let cpr = try forward.raster(for: fixture.cpr(), binaryProjection: .referencePlane)
      #expect(cpr.order == forward.order && cpr.legends == forward.fractional.legends)
    }
  }

  @Test("mixed selection rejects ambiguity, unknown IDs and fractional visibility")
  func selectionRefusals() throws {
    let fixture = try Fixture()
    #expect(throws: MedicalSegmentationDisplayRefusal.duplicateAppearance) {
      try fixture.plan(appearances: fixture.appearances + [fixture.appearances[0]], maximum: 3)
    }
    #expect(throws: MedicalSegmentationDisplayRefusal.unknownSegment) {
      try fixture.plan(appearances: [.init(identifier: .init("missing"), color: fixture.appearances[0].color)])
    }
    #expect(throws: MedicalSegmentationDisplayRefusal.preparedSelectionMismatch) {
      try fixture.plan(visibility: .inside([fixture.fractional.segments[0].identifier]))
    }
    #expect(throws: MedicalSegmentationDisplayRefusal.preparedSelectionMismatch) {
      try Fixture(binaryID: "fractional").plan()
    }
  }

  @Test("aggregate limits and changed source refuse before mixed publication")
  func limitsAndBinding() throws {
    let fixture = try Fixture()
    #expect(throws: MedicalFractionalSegmentationRefusal.retainedPayloadLimitExceeded) { try fixture.plan(bytes: 4) }
    #expect(throws: MedicalSegmentationRefusal.segmentLimitExceeded) { try fixture.plan(maximum: 1) }
    #expect(throws: MedicalSegmentationRefusal.invalidLimits) { try fixture.plan(bytes: -1) }
    let other = try Fixture(tag: 9)
    #expect(throws: MedicalSegmentationRefusal.sourceMismatch) {
      try MedicalMixedSegmentationDisplayPlan(binaryData: fixture.data, fractionalSegmentation: other.fractional,
        reference: .init(source: fixture.source), appearances: fixture.appearances, visibility: .all,
        maximumSelectedSegments: 2, maximumRetainedPayloadBytes: 5)
    }
    let display = try fixture.plan()
    #expect(throws: MedicalSegmentationRefusal.sourceMismatch) {
      try display.raster(for: other.reformat(), binaryProjection: .referencePlane)
    }
    #expect(throws: MedicalSegmentationRefusal.sourceMismatch) {
      try display.raster(for: other.cpr(), binaryProjection: .referencePlane)
    }
  }

  @Test("cancelled preparation and MPR/CPR rebinding publish no mixed plan")
  func cancellation() async throws {
    let fixture = try Fixture(), display = try fixture.plan()
    let reformat = try fixture.reformat(), cpr = try fixture.cpr()
    await Task {
      unsafe withUnsafeCurrentTask { unsafe $0?.cancel() }
      #expect(throws: CancellationError.self) { try fixture.plan() }
      #expect(throws: CancellationError.self) {
        try display.raster(for: reformat, binaryProjection: .referencePlane)
      }
      #expect(throws: CancellationError.self) {
        try display.raster(for: cpr, binaryProjection: .referencePlane)
      }
    }.value
    #expect(try fixture.plan().contentIdentity == display.contentIdentity)
  }

  private struct Fixture {
    let source: MedicalReformatSource
    let data: MedicalSegmentationDisplayData
    let fractional: MedicalFractionalSegmentation
    let appearances: [MedicalSegmentAppearance]

    init(meaning: MedicalFractionalSegmentationMeaning = .probability, tag: UInt8 = 1,
      binaryID: String = "binary") throws {
      let identity = VoxeliaOpaqueIdentity(domain: try .init("voxelia.test.mixed-medical.v1"), canonicalPayload: [tag])
      let geometry = try VoxelCenterGeometry(dimensions: .init(x: 3, y: 1, z: 1), origin: .init(x: 0, y: 0, z: 0),
        xDirection: .init(x: 1, y: 0, z: 0), yDirection: .init(x: 0, y: 1, z: 0), zDirection: .init(x: 0, y: 0, z: 1),
        spacing: .init(x: 1, y: 1, z: 1))
      let volume = try NativeScalarVolume(storage: .init(adopting: [0, 37, 100], budget: .init(maximumBytes: 3)),
        layout: .init(dimensions: geometry.dimensions, encoding: .unsignedInteger8, components: [.scalar]),
        byteOrder: .littleEndian, significantBits: .fullWidth(for: .unsignedInteger8), calibration: .identity,
        polarity: .lowValuesDark, geometry: geometry, sourceIdentity: identity)
      let domain = try ScalarValueDomainDescriptor(identity: .init(opaqueIdentity: identity), unit: nil, provenance: nil)
      source = try .init(field: .init(sourceVolume: volume), coordinateSpaceIdentity: identity,
        convention: .leftPosteriorSuperior, valuePipeline: .init(inputDomain: domain, outputDomain: domain, transform: .identity))
      let mask = try BinaryVoxelMask(packedBits: .init(adopting: [3], budget: .init(maximumBytes: 1)),
        geometry: geometry, sourceIdentity: identity)
      let binary = try MedicalBinarySegment(identifier: .init(binaryID), reference: .init(source: source),
        source: source, mask: mask, coverage: .completeSource, provenanceIdentity: identity, maximumValidationBytes: 1)
      let segmentation = try MedicalSegmentation(source: source, segments: [binary], maximumSegments: 1,
        maximumRetainedMaskBytes: 1)
      data = try .init(segmentation: segmentation, source: source, selectedSegments: [binary.identifier],
        visibilitySegments: [], maximumSelectedSegments: 1, maximumPackedBytes: 1, maximumWorkingBytes: 0)
      let fraction = try MedicalFractionalSegment(identifier: .init("fractional"), reference: .init(source: source),
        source: source, numerators: volume, coverage: .assessedVoxels(mask), meaning: meaning, maximum: 100,
        provenanceIdentity: identity, maximumRetainedPayloadBytes: 4, maximumValidationVoxels: 3)
      fractional = try .init(source: source, segments: [fraction], maximumSegments: 1, maximumRetainedPayloadBytes: 4)
      appearances = try [MedicalSegmentAppearance(identifier: binary.identifier,
        color: .init(red: 1, green: 0, blue: 0, opacity: 0.5)),
        .init(identifier: fraction.identifier, color: .init(red: 0, green: 1, blue: 0, opacity: 0.5))]
    }

    func plan(appearances: [MedicalSegmentAppearance]? = nil, visibility: MedicalSegmentationVisibility = .all,
      maximum: Int = 2, bytes: Int = 5) throws -> MedicalMixedSegmentationDisplayPlan {
      try .init(binaryData: data, fractionalSegmentation: fractional, reference: .init(source: source),
        appearances: appearances ?? self.appearances, visibility: visibility,
        maximumSelectedSegments: maximum, maximumRetainedPayloadBytes: bytes)
    }

    func reformat() throws -> MedicalReformatPlan {
      try .init(source: source, prescription: .init(grid: .init(frame: source.field.volume.geometry.frame,
        columns: 3, rows: 1, columnSpacing: 1, rowSpacing: 1),
        coordinateSpaceIdentity: source.coordinateSpaceIdentity, convention: source.convention),
        slab: .init(mode: .averageIntensity, thicknessMM: 2, maximumSampleSpacingMM: 1, maximumSamples: 3), interpolation: .linear)
    }

    func cpr() throws -> MedicalCPRPlan {
      let geometry = try MedicalImageGeometry(source: source), prescription = try reformat().prescription
      let locations = try [0.0, 2.0].map { try geometry.centerPlaneLocation(at: .init(x: $0, y: 0), in: prescription) }
      let frames = try MedicalCenterline(source: source, locations: locations, maximumPointCount: 2)
        .frames(maximumStationSpacingMM: 1, maximumStationCount: 3, initialNormal: source.field.volume.geometry.frame.yAxis)
      return try .init(source: source, frames: frames, prescription: .init(style: .straightened, halfWidthMM: 1,
        samplesAcross: 3, rollRadians: 0, slab: .init(mode: .slice, thicknessMM: 0, maximumSampleSpacingMM: 1,
          maximumSamples: 1), interpolation: .nearest, maximumRowCount: 3, maximumPixelCount: 9))
    }
  }
}
