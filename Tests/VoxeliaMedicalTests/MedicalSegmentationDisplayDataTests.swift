// SPDX-License-Identifier: MIT
import Testing
import VoxeliaCore
import VoxeliaImaging
import VoxeliaMedical
import VoxeliaRendering
import VoxeliaSpatial
import VoxeliaStorage

@Suite("Reusable Medical segmentation display data")
struct MedicalSegmentationDisplayDataTests {
  @Test("palette order and inside/outside reuse one prepared union across volume and planes")
  func reuse() throws {
    let source = try source(), segmentation = try segments(source)
    let selected = try identifiers(3), visible = try identifiers(2)
    let data = try prepare(segmentation, source, selected: selected, visible: visible)
    #expect(data.maskData.masks.count == 4 && data.maskData.packedByteCount == 4)
    #expect(data.derivedMaskBytes == 1 && data.workingMaskBytes == 1)
    let reformat = try reformat(source)
    for inverted in [false, true] {
      for index in 0..<12 {
        let visibility: MedicalSegmentationVisibility = inverted ? .outside(visible) : .inside(visible)
        let appearance = try MedicalSegmentAppearance(identifier: identifier(2),
          color: .init(red: Double(index) / 12, green: 0, blue: 1, opacity: 0.5))
        let styles = try [appearance, self.appearance(0)]
        let plan = try MedicalSegmentationDisplayPlan(data: data, source: source,
          appearances: index.isMultiple(of: 2) ? styles : styles.reversed(), visibility: visibility)
        #expect(plan.masking.data == data.maskData && plan.preparedData.contentIdentity == data.contentIdentity)
        #expect(plan.masking.invertsVisibility == inverted)
        #expect(plan.assessments == data.assessments && plan.derivedMaskBytes == data.derivedMaskBytes)
        for projection in MedicalSegmentationPlaneProjection.allCases {
          let plane = try MedicalSegmentationPlanePlan(display: plan, reformat: reformat, projection: projection)
          #expect(plane.masking.selection == plan.masking && plane.assessments == data.assessments)
        }
      }
    }
    #expect(segmentation.segments.map(\.mask.selectedVoxelCount) == [1, 1, 1])
  }

  @Test("convenience construction and reusable data have identical canonical plan identities")
  func convenienceIdentity() throws {
    let source = try source(), segmentation = try segments(source)
    let data = try prepare(segmentation, source, selected: identifiers(3), visible: identifiers(2))
    let styles = try [appearance(2)]
    for visibility in try [MedicalSegmentationVisibility.inside(identifiers(2)), .outside(identifiers(2))] {
      let reused = try MedicalSegmentationDisplayPlan(data: data, source: source, appearances: styles, visibility: visibility)
      let direct = try MedicalSegmentationDisplayPlan(segmentation: segmentation, source: source,
        appearances: styles, visibility: visibility, maximumSelectedSegments: 3, maximumPackedBytes: 4, maximumWorkingBytes: 1)
      #expect(reused.masking == direct.masking && reused.contentIdentity == direct.contentIdentity)
      let reformat = try reformat(source)
      let a = try MedicalSegmentationPlanePlan(display: reused, reformat: reformat, projection: .anySampleInSlab)
      let b = try MedicalSegmentationPlanePlan(segmentation: segmentation, reformat: reformat,
        projection: .anySampleInSlab, appearances: styles, visibility: visibility,
        maximumSelectedSegments: 3, maximumPackedBytes: 4, maximumWorkingBytes: 1)
      #expect(a.masking == b.masking && a.contentIdentity == b.contentIdentity)
    }
  }

  @Test("data identity binds Medical identifiers even when the packed field list is unchanged")
  func identifierBinding() throws {
    let source = try source(), segmentation = try segments(source), selected = try identifiers(3)
    let a = try prepare(segmentation, source, selected: selected, visible: [identifier(0)], working: 0)
    let b = try prepare(segmentation, source, selected: selected, visible: [identifier(1)], working: 0)
    let c = try prepare(segmentation, source, selected: selected, visible: [], working: 0)
    #expect(a.maskData.contentIdentity == b.maskData.contentIdentity && b.maskData.contentIdentity == c.maskData.contentIdentity)
    #expect(Set([a.contentIdentity, b.contentIdentity, c.contentIdentity]).count == 3)
    let same = try prepare(segmentation, source, selected: Set(selected.reversed()), visible: [identifier(0)], working: 0)
    #expect(a.contentIdentity == same.contentIdentity)
  }

  @Test("reuse requires exact selected and visibility identifier sets")
  func selectionMismatch() throws {
    let source = try source(), segmentation = try segments(source)
    let data = try prepare(segmentation, source, selected: identifiers(3), visible: identifiers(2))
    let styles = try (0..<3).map(appearance)
    for visibility in try [MedicalSegmentationVisibility.all, .inside([identifier(0)]), .outside([identifier(2)])] {
      #expect(throws: MedicalSegmentationDisplayRefusal.preparedSelectionMismatch) {
        try MedicalSegmentationDisplayPlan(data: data, source: source, appearances: styles, visibility: visibility)
      }
    }
    #expect(throws: MedicalSegmentationDisplayRefusal.preparedSelectionMismatch) {
      try MedicalSegmentationDisplayPlan(data: data, source: source, appearances: [], visibility: .inside(identifiers(2)))
    }
    #expect(throws: MedicalSegmentationDisplayRefusal.duplicateAppearance) {
      try MedicalSegmentationDisplayPlan(data: data, source: source,
        appearances: [appearance(2), appearance(2)], visibility: .inside(identifiers(2)))
    }
    #expect(throws: MedicalSegmentationDisplayRefusal.emptyVisibility) {
      try MedicalSegmentationDisplayPlan(data: data, source: source, appearances: styles, visibility: .outside([]))
    }
  }

  @Test("source, space and full convention are revalidated for both restyling and plane reuse")
  func applicability() throws {
    let source = try source(), segmentation = try segments(source)
    let data = try prepare(segmentation, source, selected: identifiers(2), visible: identifiers(2))
    let plan = try MedicalSegmentationDisplayPlan(data: data, source: source, appearances: [], visibility: .inside(identifiers(2)))
    for (other, error) in [(try self.source(tag: 9), MedicalSegmentationRefusal.sourceMismatch),
      (try self.source(space: 9), .coordinateSpaceMismatch), (try self.source(ras: true), .coordinateConventionMismatch)] {
      #expect(throws: error) {
        try MedicalSegmentationDisplayPlan(data: data, source: other, appearances: [], visibility: .outside(identifiers(2)))
      }
      #expect(throws: error) {
        try MedicalSegmentationPlanePlan(display: plan, reformat: reformat(other), projection: .referencePlane)
      }
    }
  }

  @Test("public preparation refuses unknown, inconsistent and over-budget data before union")
  func preparationAdmission() throws {
    let source = try source(), segmentation = try segments(source)
    #expect(throws: MedicalSegmentationDisplayRefusal.emptySelection) {
      try prepare(segmentation, source, selected: [], visible: [])
    }
    #expect(throws: MedicalSegmentationDisplayRefusal.preparedSelectionMismatch) {
      try prepare(segmentation, source, selected: identifiers(2), visible: [identifier(2)])
    }
    #expect(throws: MedicalSegmentationDisplayRefusal.unknownSegment) {
      try prepare(segmentation, source, selected: [identifier(9)], visible: [])
    }
    #expect(throws: RenderingContractError.volumeMaskBudgetExceeded) {
      try prepare(segmentation, source, selected: identifiers(3), visible: identifiers(2), bytes: 3)
    }
    #expect(throws: MedicalSegmentationDisplayRefusal.workingMaskLimitExceeded) {
      try prepare(segmentation, source, selected: identifiers(3), visible: identifiers(3), working: 1)
    }
    let exact = try prepare(segmentation, source, selected: identifiers(3), visible: identifiers(3))
    #expect(exact.maskData.packedByteCount == 4 && exact.workingMaskBytes == 2)
  }

  @Test("cancellation is observed by preparation and every data-reuse entry point")
  func cancellation() async throws {
    let source = try source(), segmentation = try segments(source)
    let data = try prepare(segmentation, source, selected: identifiers(2), visible: identifiers(2))
    let plan = try MedicalSegmentationDisplayPlan(data: data, source: source, appearances: [], visibility: .inside(identifiers(2)))
    let reformat = try reformat(source)
    let cancelled = await Task {
      unsafe withUnsafeCurrentTask { unsafe $0?.cancel() }
      var observed = 0
      do { _ = try prepare(segmentation, source, selected: identifiers(2), visible: identifiers(2)) }
      catch is CancellationError { observed += 1 } catch { }
      do { _ = try MedicalSegmentationDisplayPlan(data: data, source: source, appearances: [], visibility: .inside(identifiers(2))) }
      catch is CancellationError { observed += 1 } catch { }
      do { _ = try MedicalSegmentationPlanePlan(display: plan, reformat: reformat, projection: .referencePlane) }
      catch is CancellationError { observed += 1 } catch { }
      return observed
    }.value
    #expect(cancelled == 3)
  }

  private func prepare(_ segmentation: MedicalSegmentation, _ source: MedicalReformatSource,
    selected: Set<MedicalSemanticIdentifier>, visible: Set<MedicalSemanticIdentifier>, bytes: Int = 4,
    working: Int = 2) throws -> MedicalSegmentationDisplayData {
    try .init(segmentation: segmentation, source: source, selectedSegments: selected, visibilitySegments: visible,
      maximumSelectedSegments: 3, maximumPackedBytes: bytes, maximumWorkingBytes: working)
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
