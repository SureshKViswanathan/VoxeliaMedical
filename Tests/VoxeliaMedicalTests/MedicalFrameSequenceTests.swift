// SPDX-License-Identifier: MIT

import Testing
import VoxeliaCore
import VoxeliaImaging
import VoxeliaMedical
import VoxeliaStorage

@Suite("Fresh source-bound acquisition timing")
struct MedicalFrameSequenceTests {
  @Test("nonuniform source timing preserves the reverse visit and frame-specific evidence")
  func sourceTiming() throws {
    let source = try sequence()
    let plan = try playback(source)
    #expect(plan.diagnosticTimingEligible && plan.reviewReason == nil)
    #expect(plan.timeline.entryStarts == [0, 10, 30, 70])
    #expect(plan.timeline.periodDuration == 90)
    let reverse = try plan.timeline.position(atPeriodOffset: 75)
    #expect(reverse.frameIndex == 1 && reverse.entryIndex == 3 && reverse.withinFrameOffset == 5)
    #expect(source.frames.map(\.originalIndex) == [0, 1, 2])
    #expect(source.frames[0].source.geometry.pixelSpacing == nil)
    #expect(source.frames[1].source.geometry.pixelSpacing?.rowMillimetres == 3)
    #expect(source.frames[0].source.valuePipeline != source.frames[1].source.valuePipeline)
    try plan.requireSequence(sequence())
  }

  @Test("partial, reordered, duplicate, missing-declaration and invalid-index sets require explicit review")
  func structure() throws {
    let valid = try sequence()
    let badSets: [([MedicalIndexedImageFrame], Int?)] = [
      (Array(valid.frames.prefix(2)), 3),
      ([valid.frames[1], valid.frames[0], valid.frames[2]], 3),
      ([valid.frames[0], valid.frames[0], valid.frames[2]], 3),
      (valid.frames, nil), (valid.frames, 0), (valid.frames, -1),
      ([.init(originalIndex: -1, source: valid.frames[0].source)], 1),
      ([.init(originalIndex: Int.max, source: valid.frames[0].source)], 1),
    ]
    for (frames, declared) in badSets {
      let source = try MedicalFrameSequence(originalIdentity: identity(9), frames: frames,
        declaredFrameCount: declared, maximumFrameCount: 3)
      #expect(!source.structuralIssues.isEmpty)
      #expect(throws: MedicalFrameSequenceRefusal.structuralReviewRequired) { try playback(source) }
      let review = try MedicalFramePlaybackPlan(sequence: source,
        timing: .review(durationsMilliseconds: Array(repeating: 25, count: frames.count), reason: .incompleteFrameSet),
        mode: .loop, budget: budget())
      #expect(!review.diagnosticTimingEligible && review.reviewReason == .incompleteFrameSet)
      #expect(review.structuralIssues == source.structuralIssues)
      #expect(review.timeline.frameCount == frames.count)
    }
    #expect(try sequence(indices: [0, 0, 2]).structuralIssues == [.nonCanonicalFrameOrder])
    let duplicate = try MedicalFrameSequence(originalIdentity: identity(9),
      frames: [.init(originalIndex: 0, source: valid.frames[0].source),
               .init(originalIndex: 1, source: valid.frames[0].source)],
      declaredFrameCount: 2, maximumFrameCount: 3)
    #expect(duplicate.structuralIssues == [.duplicateFrameIdentity])
  }

  @Test("identical review durations never promote eligibility and all reasons bind identity")
  func explicitReview() throws {
    let source = try sequence()
    let original = try playback(source)
    var identities: Set<VoxeliaDigest> = [original.contentIdentity]
    for reason in MedicalFrameReviewReason.allCases {
      let review = try MedicalFramePlaybackPlan(sequence: source,
        timing: .review(durationsMilliseconds: [10, 20, 40], reason: reason), mode: .bounce, budget: budget())
      #expect(!review.diagnosticTimingEligible && review.structuralIssues.isEmpty)
      #expect(review.timeline == original.timeline)
      #expect(identities.insert(review.contentIdentity).inserted)
    }
  }

  @Test("fresh original, geometry, value, aspect, order and interpretation changes cannot reuse a verdict")
  func identities() throws {
    let original = try sequence()
    let plan = try playback(original)
    for changed in [try sequence(originalTag: 8), try sequence(frameTag: 20),
      try sequence(aspect: 2), try sequence(scale: 4), try sequence(spacing: 4),
      try sequence(indices: [2, 1, 0])] {
      #expect(changed.contentIdentity != original.contentIdentity)
      #expect(throws: MedicalFrameSequenceRefusal.sourceMismatch) { try plan.requireSequence(changed) }
    }
    let differentInterpretation = try MedicalFramePlaybackPlan(sequence: original,
      timing: .source(durationsMilliseconds: [10, 20, 40], interpretationIdentity: identity(7)),
      mode: .bounce, budget: budget())
    #expect(differentInterpretation.contentIdentity != plan.contentIdentity)
    #expect(try playback(original, durations: [20, 10, 40]).contentIdentity != plan.contentIdentity)
    #expect(try playback(original, mode: .once).contentIdentity != plan.contentIdentity)
    #expect(try sequence(maximum: 100).contentIdentity == original.contentIdentity)
  }

  @Test("limits, missing durations and invalid cumulative timing refuse without substitution")
  func refusals() throws {
    let source = try sequence()
    #expect(throws: MedicalFrameSequenceRefusal.invalidLimit) { try sequence(maximum: 0) }
    #expect(throws: MedicalFrameSequenceRefusal.frameLimitExceeded) { try sequence(maximum: 2) }
    #expect(throws: MedicalFrameSequenceRefusal.frameLimitExceeded) {
      try MedicalFrameSequence(originalIdentity: identity(9), frames: source.frames,
        declaredFrameCount: Int.max, maximumFrameCount: 3)
    }
    #expect(throws: MedicalFrameSequenceRefusal.emptyFrameSet) {
      try MedicalFrameSequence(originalIdentity: identity(9), frames: [], declaredFrameCount: 0, maximumFrameCount: 3)
    }
    for durations: [Double] in [[], [10], [10, 20, 30, 40]] {
      #expect(throws: MedicalFrameSequenceRefusal.timingCountMismatch) { try playback(source, durations: durations) }
    }
    for invalid in [0, -1, Double.nan, .infinity] {
      #expect(throws: ScalarFrameTimelineRefusal.invalidDuration) { try playback(source, durations: [10, invalid, 40]) }
    }
    #expect(throws: ScalarFrameTimelineRefusal.unrepresentablePeriod) {
      try playback(source, durations: [Double.greatestFiniteMagnitude, 1, 1])
    }
    #expect(throws: ScalarFrameTimelineRefusal.budgetExceeded) {
      try MedicalFramePlaybackPlan(sequence: source,
        timing: .source(durationsMilliseconds: [10, 20, 40], interpretationIdentity: identity(6)),
        mode: .bounce, budget: .init(maximumFrameCount: 3, maximumEntryCount: 4, maximumPayloadBytes: 55))
    }
    #expect(try playback(source).timeline.payloadBytes == 56)
  }

  @Test("cancellation refuses fresh binding, plan construction and reuse")
  @MainActor func cancellation() async throws {
    let source = try sequence()
    let plan = try playback(source)
    let task = Task { @MainActor in
      #expect(throws: CancellationError.self) { try sequence() }
      #expect(throws: CancellationError.self) { try playback(source) }
      #expect(throws: CancellationError.self) { try plan.requireSequence(source) }
    }
    task.cancel()
    await task.value
  }

  private func identity(_ value: UInt8) throws -> VoxeliaOpaqueIdentity {
    .init(domain: try .init("voxelia.validation.frame-timing.v1"), canonicalPayload: [value])
  }

  private func budget() throws -> ScalarFrameTimelineBudget {
    try .init(maximumFrameCount: 3, maximumEntryCount: 4, maximumPayloadBytes: 56)
  }

  private func playback(_ source: MedicalFrameSequence, durations: [Double] = [10, 20, 40],
    mode: ScalarFrameTimelineMode = .bounce) throws -> MedicalFramePlaybackPlan {
    try .init(sequence: source, timing: .source(durationsMilliseconds: durations, interpretationIdentity: identity(6)),
      mode: mode, budget: budget())
  }

  private func sequence(originalTag: UInt8 = 9, frameTag: UInt8 = 10, aspect: Double = 1,
    scale: Double = 2, spacing: Double = 3, indices: [Int] = [0, 1, 2], maximum: Int = 3) throws -> MedicalFrameSequence {
    let dimensions = try VolumeDimensions(x: 2, y: 2, z: 1)
    let domain = try ScalarValueDomainDescriptor(identity: .init(opaqueIdentity: identity(1)), unit: nil, provenance: nil)
    var frames: [MedicalIndexedImageFrame] = []
    for (index, ordinal) in indices.enumerated() {
      let tag = frameTag + UInt8(index)
      let volume = try NativeScalarVolume(
        storage: ImmutableByteStorage(copying: [tag, 0, tag, 0, tag, 0, tag, 0], budget: .init(maximumBytes: 8)),
        layout: .init(dimensions: dimensions, encoding: .unsignedInteger16, components: [.scalar]),
        byteOrder: .littleEndian, significantBits: .fullWidth(for: .unsignedInteger16),
        calibration: .init(slope: 1, intercept: 0), polarity: .lowValuesDark,
        geometry: .init(dimensions: dimensions, origin: .init(x: 0, y: 0, z: 0),
          xDirection: .init(x: 1, y: 0, z: 0), yDirection: .init(x: 0, y: 1, z: 0),
          zDirection: .init(x: 0, y: 0, z: 1), spacing: .init(x: 1, y: 1, z: 1)), sourceIdentity: identity(tag))
      let frame = try ScalarImageFrame(identity: identity(tag), plane: .init(field: .init(sourceVolume: volume), zIndex: 0))
      let metric: MedicalImagePixelSpacing? = index == 0 ? nil : try .init(
        rowMillimetres: spacing, columnMillimetres: 2, calibration: .sourceDeclared)
      let source = try MedicalImageFrameSource(frame: frame,
        valuePipeline: .init(inputDomain: domain, outputDomain: domain,
          transform: .affine(.init(scale: scale + Double(index), offset: 10))),
        displayPixelAspectRatio: aspect, pixelSpacing: metric)
      frames.append(.init(originalIndex: ordinal, source: source))
    }
    return try .init(originalIdentity: identity(originalTag), frames: frames,
      declaredFrameCount: 3, maximumFrameCount: maximum)
  }
}
