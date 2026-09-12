// SPDX-License-Identifier: MIT

import Testing
import VoxeliaCore
import VoxeliaImaging
import VoxeliaMedical
import VoxeliaRendering
import VoxeliaSpatial
import VoxeliaStorage

@Suite("Source-bound CPR presentation and categorical projection")
struct MedicalCPRPresentationTests {
  @Test("continuous windows retain calibrated curved requests and every reducer")
  func continuousPresentation() throws {
    for reflected in [false, true] {
      let source = try source(reflected: reflected)
      let definition = try definition(source)
      for mode in MedicalReformatMode.allCases {
        let plan = try plan(source, mode: mode, interpolation: .linear)
        let resolved = try definition.resolve(for: plan, response: .uncalibratedGrayscale(.linearSRGB))
        let values = try ScalarSampling.execute(plan.request,
          budget: .init(maximumOutputBytes: 1024, maximumSampleCount: 100))
        let delta: Double = mode == .maximumIntensity ? 10 : mode == .minimumIntensity ? -10 : 0
        for row in 0..<3 {
          for column in 0..<3 {
            let expected = 100 - 2 * Double(column + 1 + 10 + 25 * (row + 1)) + delta
            let sample = try #require(values.samples[row * 3 + column])
            #expect(abs(sample.value - expected) < 1e-12)
            let color = try resolved.mapping.apply(to: sample.value)
            #expect(abs(color.red - (0.5 + expected / 200)) < 1e-12)
            #expect(color.red == color.green && color.green == color.blue)
          }
        }
        #expect(resolved.planIdentity == plan.contentIdentity)
        #expect(resolved.sourceFieldIdentity == source.field.fieldIdentity)
        #expect(resolved.inputValueDomain == source.valuePipeline.outputDomain)
        #expect(resolved.definitionIdentity == definition.contentIdentity)
        #expect(plan.request.interpolation == .linear)
      }
    }
  }

  @Test("integral source alternatives refuse fractional CPR without changing reconstruction")
  func integralApplicability() throws {
    let source = try source(), definition = try definition(source, input: .integralSourceSamples)
    for mode in MedicalReformatMode.allCases {
      let linear = try plan(source, mode: mode, interpolation: .linear)
      #expect(throws: MedicalPlanePresentationRefusal.integralReformatInputUnproven) {
        try definition.resolve(for: linear, response: .uncalibratedGrayscale(.linearSRGB))
      }
      let nearest = try plan(source, mode: mode)
      if mode == .averageIntensity {
        #expect(throws: MedicalPlanePresentationRefusal.integralReformatInputUnproven) {
          try definition.resolve(for: nearest, response: .uncalibratedPalette(.bone))
        }
      } else {
        _ = try definition.resolve(for: nearest, response: .uncalibratedPalette(.bone))
      }
      let window = try MedicalWindowLevel(centre: 0, width: 200, function: .linearExact)
      let adjusted = try definition.applying(.init(windowLevel: window, isInverted: false))
      _ = try adjusted.resolve(for: linear, response: .uncalibratedGrayscale(.linearSRGB))
      #expect(linear.request.interpolation == .linear)
    }
    _ = try definition.resolve(for: plan(source, mode: .averageIntensity, thickness: 0),
      response: .uncalibratedGrayscale(.linearSRGB))
  }

  @Test("source lookup and final inversion precede palette response on the real curved plan")
  func lookupAndPalette() throws {
    let source = try source(), plan = try plan(source, curved: true)
    let pipeline = try ScalarDisplayPipeline(mapping: .window(.init(centre: 2, width: 4,
      function: .linearExact, outputRange: .init(lowerBound: 0, upperBound: 4))),
      postLookup: .init(table: .init(inputOrigin: 0, inputStep: 1,
        values: [0.5, 0.25, 1, 0, 0.75], interpolation: .linear), outputRange: .normalized))
    let definition = try MedicalPlanePresentation(source: source, pipeline: pipeline, inputContract: .continuousScalar)
    let expected = [0.5, 0.25, 1, 0, 0.75]
    for inverted in [false, true] {
      let adjusted = try definition.applying(.init(windowLevel: nil, isInverted: inverted))
      let resolved = try adjusted.resolve(for: plan, response: .uncalibratedPalette(.hotIron))
      for index in 0..<5 {
        let value = inverted ? 1 - expected[index] : expected[index]
        let actual = try resolved.mapping.apply(to: Double(index))
        #expect(abs(actual.red - min(1, 3 * value)) < 1e-12)
        #expect(abs(actual.green - min(1, max(0, 3 * value - 1))) < 1e-12)
        #expect(abs(actual.blue - max(0, 3 * value - 2)) < 1e-12)
      }
      #expect(resolved.planIdentity == plan.contentIdentity && resolved.mappingColorEncoding == .iecSRGB)
      guard case .rows(let rows) = plan.request.geometry else { Issue.record("Plan lost curved geometry"); return }
      #expect(rows.frames.first?.zAxis != rows.frames.last?.zAxis)
    }
  }

  @Test("foreign source and changed value pipeline cannot reuse presentation authority")
  func presentationBinding() throws {
    let source = try source(), definition = try definition(source)
    #expect(throws: MedicalPlanePresentationRefusal.sourceMismatch) {
      try definition.resolve(for: plan(self.source(tag: 9)), response: .uncalibratedGrayscale(.linearSRGB))
    }
    let changed = try MedicalReformatSource(field: source.field, coordinateSpaceIdentity: source.coordinateSpaceIdentity,
      convention: source.convention, valuePipeline: .init(inputDomain: source.valuePipeline.inputDomain,
        outputDomain: source.valuePipeline.outputDomain, transform: .identity))
    #expect(throws: MedicalPlanePresentationRefusal.valuePipelineMismatch) {
      try definition.resolve(for: plan(changed), response: .uncalibratedGrayscale(.linearSRGB))
    }
  }

  @Test("prepared masks reuse original storage and apply explicit CPR categorical depth")
  func categoricalProjection() throws {
    for reflected in [false, true] {
      let source = try source(reflected: reflected), segmentation = try segmentation(source)
      let display = try display(segmentation, source)
      for mode in [MedicalReformatMode.maximumIntensity, .minimumIntensity, .averageIntensity] {
        let cpr = try plan(source, mode: mode)
        var identities: Set<VoxeliaDigest> = []
        for projection in MedicalSegmentationRasterProjection.allCases {
          let plan = try MedicalSegmentationRasterPlan(display: display, cpr: cpr, projection: projection)
          identities.insert(plan.contentIdentity)
          let sampler = try RenderPlaneMaskingSampler(masking: plan.masking, geometry: cpr.request.geometry)
          for row in 0..<3 {
            for column in 0..<3 {
              #expect(try (sampler.appearance(column: column, row: row) != nil)
                == (row == 1 && projection != .everySampleInSlab))
            }
          }
          #expect(plan.masking.selection.data.contentIdentity == display.preparedData.maskData.contentIdentity)
          #expect(plan.derivedMaskBytes == display.derivedMaskBytes && plan.workingMaskBytes == display.workingMaskBytes)
          #expect(plan.assessments[0].assessedVoxelCount == 5 && !plan.assessments[0].coversCompleteSource)
          if projection == .referenceSurface {
            #expect(plan.masking.depth.sampleCount == 1 && plan.masking.depth.firstOffset == 0)
          } else { #expect(plan.masking.depth == cpr.slab.depth) }
        }
        #expect(identities.count == 3)
      }
    }
  }

  @Test("curved row masks follow transverse depth and complement after categorical projection")
  func curvedMasks() throws {
    let source = try source(), segmentation = try segmentation(source)
    let cpr = try plan(source, mode: .maximumIntensity, curved: true)
    #expect(cpr.request.geometry.rows == 4)
    let identifier = try MedicalSemanticIdentifier("segment.a")
    for outside in [false, true] {
      let display = try MedicalSegmentationDisplayPlan(segmentation: segmentation, source: source,
        appearances: [appearance()], visibility: outside ? .outside([identifier]) : .inside([identifier]),
        maximumSelectedSegments: 1, maximumPackedBytes: 16, maximumWorkingBytes: 0)
      for projection in MedicalSegmentationRasterProjection.allCases {
        let mask = try MedicalSegmentationRasterPlan(display: display, cpr: cpr, projection: projection)
        let sampler = try RenderPlaneMaskingSampler(masking: mask.masking, geometry: cpr.request.geometry)
        for row in 0..<4 {
          for column in 0..<3 {
            // Original path z stations are 1, 5/3, 7/3, 3. Across is y;
            // the independent mask contains y=2,z=2 only. Each transverse
            // slab reaches z=2 but also samples outside that categorical plane.
            let included = column == 1 && (projection == .anySampleInSlab
              || (projection == .referenceSurface && (row == 1 || row == 2)))
            #expect(try sampler.allows(column: column, row: row) == (outside ? !included : included))
            #expect(try (sampler.appearance(column: column, row: row) != nil) == included)
          }
        }
      }
    }
  }

  @Test("prepared mask reuse validates source, coordinate space and the complete convention")
  func maskBinding() throws {
    let source = try source(), display = try display(segmentation(source), source)
    for (candidate, refusal) in [(try self.source(tag: 9), MedicalSegmentationRefusal.sourceMismatch),
      (try self.source(space: 9), .coordinateSpaceMismatch),
      (try self.source(ras: true), .coordinateConventionMismatch)] {
      #expect(throws: refusal) {
        try MedicalSegmentationRasterPlan(display: display, cpr: plan(candidate), projection: .referenceSurface)
      }
    }
    let changedConvention = try MedicalCoordinateConvention(identifier: source.convention.identifier,
      positiveX: .right, positiveY: .anterior, positiveZ: .superior)
    let altered = try MedicalReformatSource(field: source.field, coordinateSpaceIdentity: source.coordinateSpaceIdentity,
      convention: changedConvention, valuePipeline: source.valuePipeline)
    #expect(throws: MedicalSegmentationRefusal.coordinateConventionMismatch) {
      try MedicalSegmentationRasterPlan(display: display, cpr: plan(altered), projection: .referenceSurface)
    }
    let cpr = try plan(source)
    let direct = try MedicalSegmentationRasterPlan(segmentation: segmentation(source), cpr: cpr,
      projection: .referenceSurface, appearances: [appearance()], visibility: .all,
      maximumSelectedSegments: 1, maximumPackedBytes: 16, maximumWorkingBytes: 0)
    let prepared = try MedicalSegmentationRasterPlan(display: display, cpr: cpr, projection: .referenceSurface)
    #expect(direct.contentIdentity == prepared.contentIdentity)
    for _ in 0..<100 {
      #expect(try MedicalSegmentationRasterPlan(display: display, cpr: cpr,
        projection: .referenceSurface).contentIdentity == prepared.contentIdentity)
    }
    #expect(throws: (any Error).self) {
      try MedicalSegmentationRasterPlan(segmentation: segmentation(source), cpr: cpr,
        projection: .referenceSurface, appearances: [appearance()], visibility: .all,
        maximumSelectedSegments: 1, maximumPackedBytes: 15, maximumWorkingBytes: 0)
    }
  }

  @Test("cancelled prepared projection cannot publish or mutate its source masks")
  func cancellation() async throws {
    let source = try source(), display = try display(segmentation(source), source), cpr = try plan(source)
    let cancelled = await Task {
      unsafe withUnsafeCurrentTask { unsafe $0?.cancel() }
      do { _ = try MedicalSegmentationRasterPlan(display: display, cpr: cpr, projection: .referenceSurface); return false }
      catch is CancellationError { return true }
      catch { return false }
    }.value
    #expect(cancelled && display.assessments[0].assessedVoxelCount == 5)
  }

  private func plan(_ source: MedicalReformatSource, mode: MedicalReformatMode = .slice,
    interpolation: ScalarInterpolation = .nearest, thickness: Double? = nil, curved: Bool = false) throws -> MedicalCPRPlan {
    let volume = try source.field.requireSourceVolume()
    let points: [FinitePoint3D] = curved
      ? [try .init(x: 1, y: 2, z: 1), try .init(x: 2, y: 2, z: 2), try .init(x: 1, y: 2, z: 3)]
      : [try .init(x: volume.geometry.frame.xAxis.x * 2, y: 2, z: 1),
         try .init(x: volume.geometry.frame.xAxis.x * 2, y: 2, z: 3)]
    let locations = try points.map { point in
      let grid = try ScalarSamplingGrid(frame: .init(origin: point, xAxis: volume.geometry.frame.xAxis,
        yAxis: volume.geometry.frame.yAxis, zAxis: volume.geometry.frame.zAxis), columns: 1, rows: 1,
        columnSpacing: 1, rowSpacing: 1)
      return try MedicalImageGeometry(source: source).centerPlaneLocation(at: .init(x: 0, y: 0),
        in: .init(grid: grid, coordinateSpaceIdentity: source.coordinateSpaceIdentity, convention: source.convention))
    }
    let frames = try MedicalCenterline(source: source, locations: locations, maximumPointCount: 3)
      .frames(maximumStationSpacingMM: 1, maximumStationCount: 8,
        initialNormal: curved ? .init(x: 0, y: 1, z: 0) : volume.geometry.frame.xAxis)
    return try .init(source: source, frames: frames, prescription: .init(style: .straightened,
      halfWidthMM: 1, samplesAcross: 3, rollRadians: 0,
      slab: .init(mode: mode, thicknessMM: thickness ?? (mode == .slice ? 0 : 2),
        maximumSampleSpacingMM: 1, maximumSamples: 3), interpolation: interpolation,
      maximumRowCount: 8, maximumPixelCount: 24))
  }

  private func definition(_ source: MedicalReformatSource,
    input: MedicalPlanePresentationInput = .continuousScalar) throws -> MedicalPlanePresentation {
    try .init(source: source, pipeline: .init(mapping: .window(.init(centre: 0, width: 200,
      function: .linearExact))), inputContract: input)
  }

  private func appearance() throws -> MedicalSegmentAppearance {
    try .init(identifier: .init("segment.a"), color: .init(red: 1, green: 0, blue: 0, opacity: 0.5))
  }

  private func display(_ segmentation: MedicalSegmentation, _ source: MedicalReformatSource)
    throws -> MedicalSegmentationDisplayPlan {
    try .init(segmentation: segmentation, source: source, appearances: [appearance()], visibility: .all,
      maximumSelectedSegments: 1, maximumPackedBytes: 16, maximumWorkingBytes: 0)
  }

  private func segmentation(_ source: MedicalReformatSource) throws -> MedicalSegmentation {
    var bytes = [UInt8](repeating: 0, count: 16)
    for x in 0..<5 { let index = x + 5 * 2 + 25 * 2; bytes[index / 8] |= 1 << (index % 8) }
    let mask = try BinaryVoxelMask(packedBits: .init(copying: bytes, budget: .init(maximumBytes: 16)),
      geometry: source.field.requireSourceVolume().geometry, sourceIdentity: identity(8))
    let segment = try MedicalBinarySegment(identifier: .init("segment.a"), reference: .init(source: source),
      source: source, mask: mask, coverage: .assessedVoxels(mask), provenanceIdentity: identity(9), maximumValidationBytes: 16)
    return try .init(source: source, segments: [segment], maximumSegments: 1, maximumRetainedMaskBytes: 32)
  }

  private func identity(_ tag: UInt8) throws -> VoxeliaOpaqueIdentity {
    try .init(domain: .init("voxelia.validation.cpr-presentation.v1"), canonicalPayload: [tag])
  }

  private func source(tag: UInt8 = 1, space: UInt8 = 2, reflected: Bool = false, ras: Bool = false)
    throws -> MedicalReformatSource {
    let dimensions = try VolumeDimensions(x: 5, y: 5, z: 5)
    let volume = try NativeScalarVolume(storage: .init(copying: Array(UInt8(0)...UInt8(124)),
      budget: .init(maximumBytes: 125)), layout: .init(dimensions: dimensions, encoding: .unsignedInteger8,
        components: [.scalar]), byteOrder: .littleEndian, significantBits: .fullWidth(for: .unsignedInteger8),
      calibration: .init(slope: -2, intercept: 100), polarity: .lowValuesDark,
      geometry: .init(dimensions: dimensions, origin: .init(x: 0, y: 0, z: 0),
        xDirection: .init(x: reflected ? -1 : 1, y: 0, z: 0), yDirection: .init(x: 0, y: 1, z: 0),
        zDirection: .init(x: 0, y: 0, z: 1), spacing: .init(x: 1, y: 1, z: 1)), sourceIdentity: identity(tag))
    let domain = try ScalarValueDomainDescriptor(identity: .init(opaqueIdentity: identity(3)), unit: nil, provenance: nil)
    return try .init(field: .init(sourceVolume: volume), coordinateSpaceIdentity: identity(space),
      convention: ras ? .rightAnteriorSuperior : .leftPosteriorSuperior,
      valuePipeline: .init(inputDomain: domain, outputDomain: domain, transform: .affine(.init(scale: -2, offset: 100))))
  }
}
