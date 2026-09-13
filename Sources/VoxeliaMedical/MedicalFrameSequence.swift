// SPDX-License-Identifier: MIT

#if !arch(arm64)
  #error("VoxeliaMedical supports ARM64 only.")
#endif
#if !(os(macOS) || os(iOS) || os(tvOS) || os(visionOS))
  #error("VoxeliaMedical supports only macOS, iOS, tvOS and visionOS.")
#endif

import VoxeliaCore
import VoxeliaImaging

public enum MedicalFrameSequenceRefusal: String, CaseIterable, Error, Sendable {
  case invalidLimit = "VOX-MED-TIME-001"
  case frameLimitExceeded = "VOX-MED-TIME-002"
  case emptyFrameSet = "VOX-MED-TIME-003"
  case timingCountMismatch = "VOX-MED-TIME-004"
  case structuralReviewRequired = "VOX-MED-TIME-005"
  case sourceMismatch = "VOX-MED-TIME-006"
}

public enum MedicalFrameSequenceIssue: String, CaseIterable, Hashable, Sendable {
  case declaredCountUnavailable, invalidDeclaredCount, countMismatch
  case nonCanonicalFrameOrder, duplicateFrameIdentity
}

/// The ingress owner supplies each original ordinal alongside its independently
/// interpreted frame. Array order is retained, never sorted or made spatial.
public struct MedicalIndexedImageFrame: Sendable {
  public let originalIndex: Int
  public let source: MedicalImageFrameSource

  public init(originalIndex: Int, source: MedicalImageFrameSource) {
    self.originalIndex = originalIndex
    self.source = source
  }
}

/// Fresh interpreted evidence, not a saved playback verdict. Ingress establishes
/// original membership; this contract binds that identity, every supplied ordinal,
/// sample identity, value pipeline, geometry and display aspect. It neither proves
/// spatial volume regularity nor allocates/decodes pixels. The storage owner must
/// separately admit the aggregate backing allocations retained by these frames.
public struct MedicalFrameSequence: Sendable {
  public let originalIdentity: VoxeliaOpaqueIdentity
  public let frames: [MedicalIndexedImageFrame]
  public let declaredFrameCount: Int?
  public let structuralIssues: [MedicalFrameSequenceIssue]
  public let contentIdentity: VoxeliaDigest

  public init(originalIdentity: VoxeliaOpaqueIdentity, frames: [MedicalIndexedImageFrame],
    declaredFrameCount: Int?, maximumFrameCount: Int) throws {
    try Task.checkCancellation()
    guard maximumFrameCount > 0 else { throw MedicalFrameSequenceRefusal.invalidLimit }
    guard !frames.isEmpty else { throw MedicalFrameSequenceRefusal.emptyFrameSet }
    guard frames.count <= maximumFrameCount,
      declaredFrameCount.map({ $0 <= maximumFrameCount }) ?? true
    else { throw MedicalFrameSequenceRefusal.frameLimitExceeded }
    var issues: Set<MedicalFrameSequenceIssue> = []
    var identities: Set<VoxeliaOpaqueIdentity> = []
    var encoder = CanonicalDigestEncoder(
      domain: try VoxeliaDigestDomain("voxelia.medical.frame-sequence.v1"))
    encoder.append(originalIdentity.digest)
    if let declaredFrameCount {
      encoder.append("declared"); encoder.append(String(declaredFrameCount))
      if declaredFrameCount <= 0 { issues.insert(.invalidDeclaredCount) }
      if declaredFrameCount != frames.count { issues.insert(.countMismatch) }
    } else {
      encoder.append("undeclared"); issues.insert(.declaredCountUnavailable)
    }
    encoder.append(UInt64(frames.count))
    for (position, frame) in frames.enumerated() {
      try Task.checkCancellation()
      if frame.originalIndex != position { issues.insert(.nonCanonicalFrameOrder) }
      if !identities.insert(frame.source.frame.identity).inserted {
        issues.insert(.duplicateFrameIdentity)
      }
      encoder.append(String(frame.originalIndex))
      encoder.append(frame.source.frame.contentIdentity)
      encoder.append(frame.source.valuePipeline.contentIdentity)
      encoder.append(frame.source.geometry.contentIdentity)
      try encoder.append(frame.source.displayPixelAspectRatio)
    }
    self.originalIdentity = originalIdentity
    self.frames = frames
    self.declaredFrameCount = declaredFrameCount
    structuralIssues = MedicalFrameSequenceIssue.allCases.filter { issues.contains($0) }
    contentIdentity = encoder.finalize()
    try Task.checkCancellation()
  }
}

/// Explicit reason for using caller-selected review timing. No rate is built in.
public enum MedicalFrameReviewReason: String, CaseIterable, Hashable, Sendable {
  case sourceTimingUnavailable, sourceTimingInvalid, incompleteFrameSet, callerSelectedRate
}

/// Durations are already interpreted display durations for supplied frame order,
/// in milliseconds. Source-format attribute selection, vector conversion and
/// endpoint conventions belong to ingress and are bound by interpretationIdentity.
public enum MedicalFrameTiming: Sendable {
  case source(durationsMilliseconds: [Double], interpretationIdentity: VoxeliaOpaqueIdentity)
  case review(durationsMilliseconds: [Double], reason: MedicalFrameReviewReason)
}

/// Source-bound timing qualification only, never permission for clinical use.
/// Source timing requires a complete canonical frame set. Review is explicit and
/// always ineligible, even if its numbers equal source timing. Invalid timing and
/// budget failures propagate from Core; no fallback, task or clock is selected.
public struct MedicalFramePlaybackPlan: Sendable {
  public let sequenceIdentity: VoxeliaDigest
  public let timeline: ScalarFrameTimeline
  public let structuralIssues: [MedicalFrameSequenceIssue]
  public let reviewReason: MedicalFrameReviewReason?
  public let diagnosticTimingEligible: Bool
  public let contentIdentity: VoxeliaDigest

  public init(sequence: MedicalFrameSequence, timing: MedicalFrameTiming,
    mode: ScalarFrameTimelineMode, budget: ScalarFrameTimelineBudget) throws {
    try Task.checkCancellation()
    var encoder = CanonicalDigestEncoder(
      domain: try VoxeliaDigestDomain("voxelia.medical.frame-playback-plan.v1"))
    encoder.append(sequence.contentIdentity)
    let durations: [Double]
    switch timing {
    case .source(let milliseconds, let interpretationIdentity):
      guard sequence.structuralIssues.isEmpty else {
        throw MedicalFrameSequenceRefusal.structuralReviewRequired
      }
      durations = milliseconds
      reviewReason = nil
      encoder.append("source"); encoder.append(interpretationIdentity.digest)
    case .review(let milliseconds, let reason):
      durations = milliseconds
      reviewReason = reason
      encoder.append("review"); encoder.append(reason.rawValue)
    }
    guard durations.count == sequence.frames.count else {
      throw MedicalFrameSequenceRefusal.timingCountMismatch
    }
    timeline = try ScalarFrameTimeline(durations: durations, mode: mode, budget: budget)
    sequenceIdentity = sequence.contentIdentity
    structuralIssues = sequence.structuralIssues
    diagnosticTimingEligible = reviewReason == nil && structuralIssues.isEmpty
    encoder.append(timeline.contentIdentity)
    contentIdentity = encoder.finalize()
    try Task.checkCancellation()
  }

  /// Fresh sources must match the full evidence binding, not just frame count.
  public func requireSequence(_ sequence: MedicalFrameSequence) throws {
    try Task.checkCancellation()
    guard sequence.contentIdentity == sequenceIdentity else {
      throw MedicalFrameSequenceRefusal.sourceMismatch
    }
  }
}
