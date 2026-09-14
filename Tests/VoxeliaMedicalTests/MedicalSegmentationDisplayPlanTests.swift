// SPDX-License-Identifier: MIT
import Testing
import VoxeliaCore
import VoxeliaImaging
import VoxeliaMedical
import VoxeliaRendering
import VoxeliaSpatial
import VoxeliaStorage

@Suite("Shared Medical segmentation display planning")
struct MedicalSegmentationDisplayPlanTests {
  @Test("multi-segment inside/outside shares canonical union data and preserves original assessment")
  func unionAndAssessment() throws {
    let source = try source(), segmentation = try segments(source)
    let ids = try identifiers(2)
    let inside = try plan(segmentation, source, visibility: .inside(ids))
    let outside = try plan(segmentation, source, visibility: .outside(ids))
    #expect(inside.masking.data == outside.masking.data)
    #expect(inside.contentIdentity != outside.contentIdentity)
    #expect(inside.masking.data.masks.count == 3 && inside.masking.visibilityMaskIndex == 2)
    #expect(inside.derivedMaskBytes == 1 && inside.workingMaskBytes == 1)
    #expect(inside.masking.data.masks[2].selectedVoxelCount == 2)
    #expect(inside.assessments.map(\.assessedVoxelCount) == [1, 1])
    #expect(inside.assessments.allSatisfy { !$0.coversCompleteSource })
    let a = try RenderVolumeMaskingSampler(masking: inside.masking)
    let b = try RenderVolumeMaskingSampler(masking: outside.masking)
    for index in 0..<3 {
      let point = try FinitePoint3D(x: 0, y: 0, z: Double(index))
      #expect(try a.allows(point) == (index < 2))
      #expect(try b.allows(point) == (index == 2))
    }
    #expect(try b.allows(.init(x: 5, y: 0, z: 0)))
    #expect(try segmentation.segments[0].membership(atWorldPoint: .init(x: 0, y: 0, z: 2),
      reference: segmentation.reference) == .unassessed)
    #expect(segmentation.segments.map(\.mask.selectedVoxelCount) == [1, 1, 1])
  }

  @Test("canonical union order is independent of caller set and style order")
  func canonicalOrder() throws {
    let source = try source(), segmentation = try segments(source)
    let appearances = try [appearance(0), appearance(1)]
    let ids = try identifiers(2)
    let a = try plan(segmentation, source, appearances: appearances, visibility: .inside(ids))
    let b = try plan(segmentation, source, appearances: appearances.reversed(), visibility: .inside(Set(ids.reversed())))
    #expect(a.masking.data.contentIdentity == b.masking.data.contentIdentity)
    #expect(a.contentIdentity != b.contentIdentity)
    #expect(a.masking.appearances.map(\.maskIndex) == [0, 1])
    #expect(b.masking.appearances.map(\.maskIndex) == [1, 0])
    let again = try plan(segmentation, source, appearances: appearances, visibility: .inside(ids))
    #expect(a.contentIdentity == again.contentIdentity)
    let single = try plan(segmentation, source, visibility: .outside([identifier(0)]), bytes: 1, working: 0)
    #expect(single.masking.data.masks.count == 1 && single.derivedMaskBytes == 0 && single.workingMaskBytes == 0)
    #expect(single.masking.data.masks[0] == segmentation.segments[0].mask)
  }

  @Test("plane and volume share selection while complement follows explicit categorical slab projection")
  func sharedPlaneSelection() throws {
    let source = try source(), segmentation = try segments(source)
    let visibility = try MedicalSegmentationVisibility.outside(identifiers(2))
    let display = try plan(segmentation, source, visibility: visibility)
    for mode in [MedicalReformatMode.maximumIntensity, .minimumIntensity, .averageIntensity] {
      let reformat = try reformat(source, mode: mode)
      for projection in MedicalSegmentationPlaneProjection.allCases {
        let plane = try MedicalSegmentationPlanePlan(segmentation: segmentation, reformat: reformat,
          projection: projection, appearances: [], visibility: visibility,
          maximumSelectedSegments: 3, maximumPackedBytes: 4, maximumWorkingBytes: 2)
        #expect(plane.masking.selection == display.masking && plane.assessments == display.assessments)
        #expect(plane.derivedMaskBytes == display.derivedMaskBytes && plane.workingMaskBytes == display.workingMaskBytes)
        let sampler = try RenderPlaneMaskingSampler(masking: plane.masking, grid: reformat.request.grid)
        #expect(try sampler.allows(column: 0, row: 0) == (projection == .everySampleInSlab))
      }
    }
  }

  @Test("former single-isolation initializer delegates without changing plane identity")
  func priorPlaneIdentity() throws {
    let source = try source(), segmentation = try segments(source), reformat = try reformat(source)
    let id = try identifier(0), appearance = try appearance(0)
    let previousAPI = try MedicalSegmentationPlanePlan(segmentation: segmentation, reformat: reformat,
      projection: .referencePlane, appearances: [appearance], isolatedSegment: id,
      maximumSelectedSegments: 3, maximumPackedBytes: 4)
    let explicit = try MedicalSegmentationPlanePlan(segmentation: segmentation, reformat: reformat,
      projection: .referencePlane, appearances: [appearance], visibility: .inside([id]),
      maximumSelectedSegments: 3, maximumPackedBytes: 4, maximumWorkingBytes: 0)
    let selection = try RenderVolumeMasking(data: .init(masks: [segmentation.segments[0].mask],
      maximumMaskCount: 3, maximumPackedBytes: 4), visibilityMaskIndex: 0, visibleOutsideMask: false,
      appearances: [.init(maskIndex: 0, value: appearance.color)], maximumAppearanceCount: 3)
    let masking = try RenderPlaneMasking(selection: selection,
      depth: .init(firstOffset: 0, lastOffset: 0, sampleCount: 1), reduction: .any)
    var encoder = CanonicalDigestEncoder(domain: try .init("voxelia.medical.segmentation-plane-plan.v1"))
    encoder.append(segmentation.contentIdentity)
    encoder.append(reformat.contentIdentity)
    encoder.append(MedicalSegmentationPlaneProjection.referencePlane.rawValue)
    encoder.append(masking.contentIdentity)
    encoder.append(UInt64(1))
    encoder.append(id.rawValue)
    #expect(previousAPI.contentIdentity == encoder.finalize())
    #expect(explicit.contentIdentity == previousAPI.contentIdentity)
  }

  @Test("source, patient space and full convention remain mandatory before display")
  func applicability() throws {
    let segmentation = try segments(source())
    for (source, error) in [(try source(tag: 9), MedicalSegmentationRefusal.sourceMismatch),
      (try source(space: 9), .coordinateSpaceMismatch), (try source(ras: true), .coordinateConventionMismatch)] {
      #expect(throws: error) {
        try plan(segmentation, source, visibility: .outside([identifier(0)]))
      }
    }
  }

  @Test("union payload and peak temporary bytes are admitted before Core algebra")
  func budgetsAndSelection() throws {
    let source = try source(), segmentation = try segments(source)
    let two = try MedicalSegmentationVisibility.inside(identifiers(2))
    let three = try MedicalSegmentationVisibility.outside(identifiers(3))
    #expect(throws: RenderingContractError.volumeMaskBudgetExceeded) {
      try plan(segmentation, source, visibility: two, bytes: 2)
    }
    #expect(throws: MedicalSegmentationDisplayRefusal.workingMaskLimitExceeded) {
      try plan(segmentation, source, visibility: two, working: 0)
    }
    #expect(throws: MedicalSegmentationDisplayRefusal.workingMaskLimitExceeded) {
      try plan(segmentation, source, visibility: three, working: 1)
    }
    let exact = try plan(segmentation, source, visibility: three, bytes: 4, working: 2)
    #expect(exact.masking.data.packedByteCount == 4 && exact.workingMaskBytes == 2 && exact.derivedMaskBytes == 1)
    #expect(throws: MedicalSegmentationRefusal.segmentLimitExceeded) {
      try plan(segmentation, source, visibility: two, maximum: 1)
    }
    #expect(throws: MedicalSegmentationRefusal.invalidLimits) {
      try plan(segmentation, source, visibility: two, working: -1)
    }
    #expect(throws: MedicalSegmentationDisplayRefusal.emptyVisibility) {
      try plan(segmentation, source, appearances: [appearance(0)], visibility: .inside([]))
    }
    #expect(throws: MedicalSegmentationDisplayRefusal.emptySelection) {
      try plan(segmentation, source, visibility: .all)
    }
    #expect(throws: MedicalSegmentationDisplayRefusal.unknownSegment) {
      try plan(segmentation, source, visibility: .outside([identifier(9)]))
    }
    #expect(throws: MedicalSegmentationDisplayRefusal.duplicateAppearance) {
      try plan(segmentation, source, appearances: [appearance(0), appearance(0)], visibility: .all)
    }
  }

  @Test("pre-cancelled multi-segment planning preserves original masks")
  func cancellation() async throws {
    let source = try source(), segmentation = try segments(source)
    let cancelled = await Task {
      unsafe withUnsafeCurrentTask { unsafe $0?.cancel() }
      do { _ = try plan(segmentation, source, visibility: .outside(identifiers(3))); return false }
      catch is CancellationError { return true }
      catch { return false }
    }.value
    #expect(cancelled && segmentation.segments.map(\.mask.selectedVoxelCount) == [1, 1, 1])
  }

  private func plan(_ segmentation: MedicalSegmentation, _ source: MedicalReformatSource,
    appearances: [MedicalSegmentAppearance] = [], visibility: MedicalSegmentationVisibility,
    maximum: Int = 3, bytes: Int = 4, working: Int = 2) throws -> MedicalSegmentationDisplayPlan {
    try .init(segmentation: segmentation, source: source, appearances: appearances, visibility: visibility,
      maximumSelectedSegments: maximum, maximumPackedBytes: bytes, maximumWorkingBytes: working)
  }

  private func identifier(_ index: Int) throws -> MedicalSemanticIdentifier { try .init("segment.\(index)") }
  private func identifiers(_ count: Int) throws -> Set<MedicalSemanticIdentifier> { try Set((0..<count).map(identifier)) }
  private func appearance(_ index: Int) throws -> MedicalSegmentAppearance {
    try .init(identifier: identifier(index), color: .init(red: Double(index % 2), green: 0, blue: 1, opacity: 0.5))
  }
  private func identity(_ tag: UInt8) throws -> VoxeliaOpaqueIdentity {
    try .init(domain: .init("voxelia.tests.medical-display.v1"), canonicalPayload: [tag])
  }
  private func segments(_ source: MedicalReformatSource) throws -> MedicalSegmentation {
    let segments = try (0..<3).map { index in
      let mask = try BinaryVoxelMask(packedBits: .init(copying: [UInt8(1 << index)], budget: .init(maximumBytes: 1)),
        geometry: source.field.volume.geometry, sourceIdentity: identity(UInt8(index + 10)))
      return try MedicalBinarySegment(identifier: identifier(index), reference: .init(source: source), source: source,
        mask: mask, coverage: .assessedVoxels(mask), provenanceIdentity: identity(UInt8(index + 20)), maximumValidationBytes: 1)
    }
    return try .init(source: source, segments: segments.reversed(), maximumSegments: 3, maximumRetainedMaskBytes: 6)
  }
  private func reformat(_ source: MedicalReformatSource, mode: MedicalReformatMode = .maximumIntensity) throws -> MedicalReformatPlan {
    let prescription = try MedicalPlanePrescription.radiological(.axial, firstCenter: .init(x: 0, y: 0, z: 1),
      columns: 1, rows: 1, columnSpacingMM: 1, rowSpacingMM: 1,
      coordinateSpaceIdentity: source.coordinateSpaceIdentity, convention: source.convention)
    return try .init(source: source, prescription: prescription,
      slab: .init(mode: mode, thicknessMM: 2, maximumSampleSpacingMM: 1, maximumSamples: 3), interpolation: .linear)
  }
  private func source(tag: UInt8 = 1, space: UInt8 = 2, ras: Bool = false) throws -> MedicalReformatSource {
    let size = try VolumeDimensions(x: 1, y: 1, z: 3)
    let volume = try NativeScalarVolume(storage: .init(copying: [1, 2, 3], budget: .init(maximumBytes: 3)),
      layout: .init(dimensions: size, encoding: .unsignedInteger8, components: [.scalar]), byteOrder: .littleEndian,
      significantBits: .fullWidth(for: .unsignedInteger8), calibration: .identity, polarity: .lowValuesDark,
      geometry: .init(dimensions: size, origin: .init(x: 0, y: 0, z: 0), xDirection: .init(x: 1, y: 0, z: 0),
        yDirection: .init(x: 0, y: 1, z: 0), zDirection: .init(x: 0, y: 0, z: 1), spacing: .init(x: 1, y: 1, z: 1)),
      sourceIdentity: identity(tag))
    let domain = try ScalarValueDomainDescriptor(identity: .init(opaqueIdentity: identity(3)), unit: nil, provenance: nil)
    return try .init(field: .init(sourceVolume: volume), coordinateSpaceIdentity: identity(space),
      convention: ras ? .rightAnteriorSuperior : .leftPosteriorSuperior,
      valuePipeline: .init(inputDomain: domain, outputDomain: domain, transform: .identity))
  }
}
