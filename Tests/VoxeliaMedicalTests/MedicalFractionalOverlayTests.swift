// SPDX-License-Identifier: MIT

import Testing
import VoxeliaCore
import VoxeliaImaging
import VoxeliaMedical
import VoxeliaRendering

struct MedicalFractionalOverlayTests {
  @Test("ordered overlapping fractions keep separate maximum and interpretation")
  func orderedLayers() throws {
    let (source, single) = try fixture()
    let first = single.segments[0]
    let second = try MedicalFractionalSegment(identifier: .init("second"), reference: single.reference,
      source: source, numerators: first.numerators, coverage: .completeSource, meaning: .occupancy,
      maximum: 200, provenanceIdentity: first.provenanceIdentity,
      maximumRetainedPayloadBytes: 3, maximumValidationVoxels: 3)
    let segmentation = try MedicalFractionalSegmentation(source: source, segments: [second, first],
      maximumSegments: 2, maximumRetainedPayloadBytes: 7)
    let red = try appearance()
    let blue = try MedicalSegmentAppearance(identifier: second.identifier,
      color: .init(red: 0, green: 0, blue: 1, opacity: 0.75))
    let forward = try MedicalFractionalSegmentationDisplayPlan(segmentation: segmentation, reference: single.reference,
      appearances: [red, blue], maximumSelectedSegments: 2, maximumRetainedPayloadBytes: 7)
    let reverse = try MedicalFractionalSegmentationDisplayPlan(segmentation: segmentation, reference: single.reference,
      appearances: [blue, red], maximumSelectedSegments: 2, maximumRetainedPayloadBytes: 7)
    #expect(forward.contentIdentity != reverse.contentIdentity)
    #expect(forward.legends.map(\.maximum) == [100, 200])
    #expect(reverse.legends.map(\.meaning) == [.occupancy, .probability])
    let layers = try forward.overlays(for: reformat(source)).layers
    let sampler = try RenderScalarOverlaySampler(overlay: layers[1].overlay)
    guard case .assessed(let sample) = try sampler.sample(atWorldPoint: .init(x: 1, y: 0, z: 0)) else {
      Issue.record("second overlapping layer lost"); return
    }
    #expect(sample.storedValue == 37 && abs(sample.appearance.opacity - 0.13875) < 1e-14)
    #expect(throws: MedicalFractionalSegmentationRefusal.retainedPayloadLimitExceeded) {
      try MedicalFractionalSegmentationDisplayPlan(segmentation: segmentation, reference: single.reference,
        appearances: [red, blue], maximumSelectedSegments: 2, maximumRetainedPayloadBytes: 6)
    }
  }

  @Test("CPR preserves reference-surface data and rejects another source")
  func curvedApplicability() throws {
    let (source, segmentation) = try fixture()
    let display = try plan(segmentation)
    #expect(try display.overlays(for: cpr(source)).contentIdentity == display.overlays(for: reformat(source)).contentIdentity)
    #expect(throws: MedicalSegmentationRefusal.sourceMismatch) {
      try display.overlays(for: cpr(fixture(tag: 9).0))
    }
  }

  @Test("cancelled display preparation and rebind do not publish")
  func cancellation() async throws {
    let (source, segmentation) = try fixture()
    let display = try plan(segmentation)
    let reformat = try reformat(source)
    await Task {
      unsafe withUnsafeCurrentTask { unsafe $0?.cancel() }
      #expect(throws: CancellationError.self) { try plan(segmentation) }
      #expect(throws: CancellationError.self) { try display.overlays(for: reformat) }
    }.value
    #expect(try display.overlays(for: reformat).layers.count == 1)
  }

  @Test("both meanings retain exact numerators and legends with explicit or complete assessment")
  func valuesAndCoverage() throws {
    for complete in [false, true] {
      for meaning in [MedicalFractionalSegmentationMeaning.probability, .occupancy] {
        let (source, segmentation) = try fixture(complete: complete, meaning: meaning)
        let plan = try plan(segmentation)
        let layers = try plan.overlays(for: reformat(source)).layers
        #expect(plan.legends.count == 1 && plan.legends[0].meaning == meaning && plan.legends[0].maximum == 100)
        #expect(plan.legends[0].assessedVoxelCount == (complete ? 3 : 2))
        #expect(plan.retainedPayloadBytes == (complete ? 3 : 4))
        #expect(layers[0].depthOffset == 0 && (layers[0].overlay.assessment == nil) == complete)
        let sampler = try RenderScalarOverlaySampler(overlay: layers[0].overlay)
        guard case .assessed(let middle) = try sampler.sample(atWorldPoint: .init(x: 1, y: 0, z: 0)) else {
          Issue.record("fractional value lost assessment"); continue
        }
        #expect(middle.storedValue == 37 && abs(middle.appearance.opacity - 0.185) < 1e-14)
        let end = try sampler.sample(atWorldPoint: .init(x: 2, y: 0, z: 0))
        if complete {
          guard case .assessed(let last) = end else { Issue.record("complete source became unknown"); continue }
          #expect(last.storedValue == 100 && last.appearance.opacity == 0.5)
        } else { #expect(end == .unassessed) }
        #expect(try plan.overlays(for: reformat(source, mode: .minimumIntensity)).contentIdentity
          == plan.overlays(for: reformat(source, mode: .maximumIntensity)).contentIdentity)
      }
    }
  }

  @Test("source mismatch, limits, duplicate and unknown selection refuse")
  func refusals() throws {
    let (source, segmentation) = try fixture()
    let plan = try plan(segmentation)
    let (_, changed) = try fixture(tag: 9)
    #expect(throws: MedicalSegmentationRefusal.sourceMismatch) {
      try MedicalFractionalSegmentationDisplayPlan(segmentation: segmentation, reference: changed.reference,
        appearances: [appearance()], maximumSelectedSegments: 1, maximumRetainedPayloadBytes: 4)
    }
    #expect(throws: MedicalSegmentationRefusal.sourceMismatch) {
      try plan.overlays(for: reformat(fixture(tag: 9).0))
    }
    #expect(throws: MedicalFractionalSegmentationRefusal.retainedPayloadLimitExceeded) {
      try self.plan(segmentation, bytes: 3)
    }
    #expect(throws: MedicalSegmentationDisplayRefusal.duplicateAppearance) {
      try MedicalFractionalSegmentationDisplayPlan(segmentation: segmentation, reference: segmentation.reference,
        appearances: [appearance(), appearance()], maximumSelectedSegments: 2, maximumRetainedPayloadBytes: 8)
    }
    #expect(throws: MedicalSegmentationDisplayRefusal.unknownSegment) {
      try MedicalFractionalSegmentationDisplayPlan(segmentation: segmentation, reference: segmentation.reference,
        appearances: [.init(identifier: .init("unknown"), color: appearance().color)],
        maximumSelectedSegments: 1, maximumRetainedPayloadBytes: 4)
    }
    #expect(try self.plan(segmentation, bytes: 8).contentIdentity == plan.contentIdentity)
    #expect(try plan.overlays(for: reformat(source)).layers[0].overlay.volume == segmentation.segments[0].numerators)
  }

  private func plan(_ segmentation: MedicalFractionalSegmentation, bytes: Int = 4) throws
    -> MedicalFractionalSegmentationDisplayPlan {
    try .init(segmentation: segmentation, reference: segmentation.reference, appearances: [appearance()],
      maximumSelectedSegments: 1, maximumRetainedPayloadBytes: bytes)
  }

  private func appearance() throws -> MedicalSegmentAppearance {
    try .init(identifier: .init("fractional"), color: .init(red: 1, green: 0, blue: 0, opacity: 0.5))
  }

  private func reformat(_ source: MedicalReformatSource, mode: MedicalReformatMode = .averageIntensity) throws -> MedicalReformatPlan {
    try .init(source: source, prescription: .init(grid: .init(frame: source.field.volume.geometry.frame,
      columns: 3, rows: 1, columnSpacing: 1, rowSpacing: 1),
      coordinateSpaceIdentity: source.coordinateSpaceIdentity, convention: source.convention),
      slab: .init(mode: mode, thicknessMM: 2, maximumSampleSpacingMM: 1, maximumSamples: 3), interpolation: .linear)
  }

  private func cpr(_ source: MedicalReformatSource) throws -> MedicalCPRPlan {
    let geometry = try MedicalImageGeometry(source: source)
    let prescription = try reformat(source).prescription
    let locations = try [0.0, 2.0].map {
      try geometry.centerPlaneLocation(at: .init(x: $0, y: 0), in: prescription)
    }
    let frames = try MedicalCenterline(source: source, locations: locations, maximumPointCount: 2)
      .frames(maximumStationSpacingMM: 1, maximumStationCount: 3,
        initialNormal: source.field.volume.geometry.frame.yAxis)
    return try .init(source: source, frames: frames, prescription: .init(style: .straightened,
      halfWidthMM: 1, samplesAcross: 3, rollRadians: 0,
      slab: .init(mode: .slice, thicknessMM: 0, maximumSampleSpacingMM: 1, maximumSamples: 1),
      interpolation: .nearest, maximumRowCount: 3, maximumPixelCount: 9))
  }

  private func fixture(complete: Bool = false, meaning: MedicalFractionalSegmentationMeaning = .probability,
    tag: UInt8 = 1) throws -> (MedicalReformatSource, MedicalFractionalSegmentation) {
    let identity = VoxeliaOpaqueIdentity(domain: try .init("voxelia.test.fractional-overlay.v1"), canonicalPayload: [tag])
    let geometry = try VoxelCenterGeometry(dimensions: .init(x: 3, y: 1, z: 1), origin: .init(x: 0, y: 0, z: 0),
      xDirection: .init(x: 1, y: 0, z: 0), yDirection: .init(x: 0, y: 1, z: 0), zDirection: .init(x: 0, y: 0, z: 1),
      spacing: .init(x: 1, y: 1, z: 1))
    let volume = try NativeScalarVolume(storage: .init(adopting: [0, 37, 100], budget: .init(maximumBytes: 3)),
      layout: .init(dimensions: geometry.dimensions, encoding: .unsignedInteger8, components: [.scalar]),
      byteOrder: .littleEndian, significantBits: .fullWidth(for: .unsignedInteger8), calibration: .identity,
      polarity: .lowValuesDark, geometry: geometry, sourceIdentity: identity)
    let domain = try ScalarValueDomainDescriptor(identity: .init(opaqueIdentity: identity), unit: nil, provenance: nil)
    let source = try MedicalReformatSource(field: .init(sourceVolume: volume), coordinateSpaceIdentity: identity,
      convention: .leftPosteriorSuperior, valuePipeline: .init(inputDomain: domain, outputDomain: domain, transform: .identity))
    let coverage: MedicalSegmentationCoverage = complete ? .completeSource : .assessedVoxels(try .init(
      packedBits: .init(adopting: [3], budget: .init(maximumBytes: 1)), geometry: geometry, sourceIdentity: identity))
    let segment = try MedicalFractionalSegment(identifier: .init("fractional"), reference: .init(source: source),
      source: source, numerators: volume, coverage: coverage, meaning: meaning, maximum: 100,
      provenanceIdentity: identity, maximumRetainedPayloadBytes: 4, maximumValidationVoxels: 3)
    return (source, try .init(source: source, segments: [segment], maximumSegments: 1, maximumRetainedPayloadBytes: 4))
  }
}
