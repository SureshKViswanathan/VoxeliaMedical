// SPDX-License-Identifier: MIT
import VoxeliaCore
import VoxeliaRendering

#if !arch(arm64)
  #error("VoxeliaMedical supports ARM64 only.")
#endif
#if !(os(macOS) || os(iOS) || os(tvOS) || os(visionOS))
  #error("VoxeliaMedical supports only macOS, iOS, tvOS and visionOS.")
#endif

/// Source-bound interleaving of categorical and continuous tint. Values retain
/// their original meaning: no conversion, threshold, renormalization or medical
/// interpretation is inferred from overlap. Core alone samples and composites.
public struct MedicalMixedSegmentationDisplayPlan: Sendable {
  public let binary: MedicalSegmentationDisplayPlan
  public let fractional: MedicalFractionalSegmentationDisplayPlan
  public let order: RenderPlaneOverlayOrder
  public let retainedPayloadBytes: Int
  public let contentIdentity: VoxeliaDigest

  /// Visibility names binary memberships only. Fractional values cannot become
  /// hide/isolate membership without a separate explicit interpretation contract.
  /// The caller's appearance order is the complete back-to-front tint order.
  public init(binaryData: MedicalSegmentationDisplayData, fractionalSegmentation: MedicalFractionalSegmentation,
    reference: MedicalSegmentationReference, appearances: [MedicalSegmentAppearance],
    visibility: MedicalSegmentationVisibility, maximumSelectedSegments: Int,
    maximumRetainedPayloadBytes: Int) throws {
    try Task.checkCancellation()
    guard maximumSelectedSegments >= 0, maximumRetainedPayloadBytes >= 0 else {
      throw MedicalSegmentationRefusal.invalidLimits
    }
    try binaryData.reference.validate(reference)
    try fractionalSegmentation.reference.validate(reference)
    guard !appearances.isEmpty else { throw MedicalSegmentationDisplayRefusal.emptySelection }
    guard appearances.count <= maximumSelectedSegments else { throw MedicalSegmentationRefusal.segmentLimitExceeded }
    let fractionalIDs = Set(fractionalSegmentation.segments.map(\.identifier))
    guard binaryData.selectedIdentifiers.isDisjoint(with: fractionalIDs),
      visibility.identifiers.isSubset(of: binaryData.selectedIdentifiers) else {
      throw MedicalSegmentationDisplayRefusal.preparedSelectionMismatch
    }
    var selected = Set<MedicalSemanticIdentifier>()
    var binaryAppearances: [MedicalSegmentAppearance] = []
    var fractionalAppearances: [MedicalSegmentAppearance] = []
    var entries: [RenderPlaneOverlayOrder.Entry] = []
    for appearance in appearances {
      try Task.checkCancellation()
      guard selected.insert(appearance.identifier).inserted else {
        throw MedicalSegmentationDisplayRefusal.duplicateAppearance
      }
      if binaryData.selectedIdentifiers.contains(appearance.identifier) {
        entries.append(.maskAppearance(binaryAppearances.count))
        binaryAppearances.append(appearance)
      } else if fractionalIDs.contains(appearance.identifier) {
        entries.append(.scalarLayer(fractionalAppearances.count))
        fractionalAppearances.append(appearance)
      } else { throw MedicalSegmentationDisplayRefusal.unknownSegment }
    }
    guard !binaryAppearances.isEmpty, !fractionalAppearances.isEmpty else {
      throw MedicalSegmentationDisplayRefusal.emptySelection
    }
    guard selected.union(visibility.identifiers).count <= maximumSelectedSegments else {
      throw MedicalSegmentationRefusal.segmentLimitExceeded
    }
    let binaryBytes = binaryData.maskData.packedByteCount
    guard binaryBytes <= maximumRetainedPayloadBytes else {
      throw MedicalFractionalSegmentationRefusal.retainedPayloadLimitExceeded
    }
    binary = try .init(data: binaryData, reference: reference, appearances: binaryAppearances, visibility: visibility)
    fractional = try .init(segmentation: fractionalSegmentation, reference: reference,
      appearances: fractionalAppearances, maximumSelectedSegments: maximumSelectedSegments,
      maximumRetainedPayloadBytes: maximumRetainedPayloadBytes - binaryBytes)
    // The fractional constructor admitted its bytes within the checked remainder.
    retainedPayloadBytes = binaryBytes + fractional.retainedPayloadBytes
    order = try .init(entries: entries, maskAppearanceCount: binaryAppearances.count,
      scalarLayerCount: fractionalAppearances.count, maximumLayers: maximumSelectedSegments)
    var encoder = CanonicalDigestEncoder(domain: try .init("voxelia.medical.mixed-segmentation-display.v1"))
    encoder.append(binary.contentIdentity)
    encoder.append(fractional.contentIdentity)
    encoder.append(order.contentIdentity)
    contentIdentity = encoder.finalize()
    try Task.checkCancellation()
  }

  /// Binary projection is explicit; fractional tint remains at the reference
  /// surface and never implies a probability reduction across slab samples.
  public func raster(for reformat: MedicalReformatPlan, binaryProjection: MedicalSegmentationRasterProjection)
    throws -> MedicalMixedSegmentationRasterPlan {
    try .init(binary: .init(display: binary, reformat: reformat, projection: binaryProjection),
      scalarOverlays: fractional.overlays(for: reformat), order: order, legends: fractional.legends)
  }

  public func raster(for cpr: MedicalCPRPlan, binaryProjection: MedicalSegmentationRasterProjection)
    throws -> MedicalMixedSegmentationRasterPlan {
    try .init(binary: .init(display: binary, cpr: cpr, projection: binaryProjection),
      scalarOverlays: fractional.overlays(for: cpr), order: order, legends: fractional.legends)
  }
}

/// Independent assessment/meaning remain available alongside the Core request
/// inputs. This carries no renderer, GPU resource, scheduler or presentation claim.
public struct MedicalMixedSegmentationRasterPlan: Sendable {
  public let binary: MedicalSegmentationRasterPlan
  public let scalarOverlays: RenderScalarPlaneOverlays
  public let order: RenderPlaneOverlayOrder
  public let legends: [MedicalFractionalOverlayLegend]
}
