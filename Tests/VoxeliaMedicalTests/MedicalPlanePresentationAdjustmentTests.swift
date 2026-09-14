// SPDX-License-Identifier: MIT

import Testing
import VoxeliaCore
import VoxeliaImaging
import VoxeliaMedical
import VoxeliaRendering
import VoxeliaStorage

@Suite("Medical source-bound window and inversion")
struct MedicalPlanePresentationAdjustmentTests {
  @Test("window replacement preserves a non-normalized intermediate range and nonlinear output LUT")
  func windowBeforeOutputLookup() throws {
    let source = try source()
    let output = try ScalarLookupDisplayMapping(
      table: .init(inputOrigin: 0, inputStep: 127.5, values: [0.1, 0.8, 0.3], interpolation: .nearest),
      outputRange: .normalized)
    let original = try definition(source, mapping: .lookupTable(.init(
      table: .init(inputOrigin: 0, inputStep: 1, values: [0, 255], interpolation: .nearest),
      outputRange: .init(lowerBound: 0, upperBound: 255))), post: output, input: .integralSourceSamples)
    let adjusted = try original.applying(.init(
      windowLevel: .init(centre: 0, width: 2, function: .linearExact), isInverted: false))
    #expect(adjusted.pipeline.postLookup == output)
    guard case .window(let window) = adjusted.pipeline.mapping else {
      Issue.record("Window replacement did not replace classification"); return
    }
    #expect(window.outputRange.lowerBound == 0 && window.outputRange.upperBound == 255)
    #expect(adjusted.inputContract == .continuousScalar)
    for (sample, expected) in [(-1.0, 0.1), (0.0, 0.8), (1.0, 0.3)] {
      #expect(try adjusted.pipeline.apply(to: sample) == expected)
    }
    #expect(adjusted.sourceFieldIdentity == original.sourceFieldIdentity)
    #expect(adjusted.valuePipelineIdentity == original.valuePipelineIdentity)
    #expect(adjusted.inputValueDomain == original.inputValueDomain)
  }

  @Test("inversion follows a nonlinear output LUT, with exact identity restoration")
  func finalInversion() throws {
    let source = try source()
    let original = try definition(source, mapping: .window(.init(centre: 0, width: 2, function: .linearExact)),
      post: .init(table: .init(inputOrigin: 0, inputStep: 0.5, values: [0.1, 0.8, 0.3],
        interpolation: .nearest), outputRange: .normalized))
    let inverse = try original.applying(.init(windowLevel: nil, isInverted: true))
    #expect(inverse.pipeline.mapping == original.pipeline.mapping)
    #expect(inverse.pipeline.postLookup?.table == original.pipeline.postLookup?.table)
    for sample in [-1.0, -0.25, 0.0, 0.25, 1.0] {
      #expect(try inverse.pipeline.apply(to: sample) == 1 - original.pipeline.apply(to: sample))
    }
    #expect(try inverse.applying(.init(windowLevel: nil, isInverted: true)) == original)
    #expect(try original.applying(.identity) == original)
    #expect(inverse.contentIdentity != original.contentIdentity)
  }

  @Test("all scalar classifications retain their existing polarity and invert exactly once")
  func classificationShapes() throws {
    let source = try source()
    for polarity in [PresentationPolarity.lowValuesDark, .lowValuesBright] {
      let mappings: [ScalarDisplayMapping] = [
        .window(try .init(centre: 0.5, width: 1, function: .linearExact, polarity: polarity)),
        .lookupTable(try .init(table: .init(inputOrigin: 0, inputStep: 1, values: [0.2, 0.9],
          interpolation: .linear), outputRange: .normalized, polarity: polarity)),
        .transferFunction(try .init(controlPoints: [.init(scalar: 0, output: 0.2),
          .init(scalar: 1, output: 0.9)], outputRange: .normalized, polarity: polarity)),
      ]
      for mapping in mappings {
        let original = try definition(source, mapping: mapping)
        let inverse = try original.applying(.init(windowLevel: nil, isInverted: true))
        for sample in [-1.0, 0.0, 0.5, 1.0, 2.0] {
          #expect(try abs(inverse.pipeline.apply(to: sample) - (1 - original.pipeline.apply(to: sample))) < 1e-14)
        }
        #expect(try inverse.applying(.init(windowLevel: nil, isInverted: true)) == original)
        let changed = try original.applying(.init(
          windowLevel: .init(centre: 4, width: 2, function: .linearExact), isInverted: false))
        #expect(try changed.pipeline.apply(to: 3) == (polarity == .lowValuesDark ? 0 : 1))
        #expect(try changed.pipeline.apply(to: 5) == (polarity == .lowValuesDark ? 1 : 0))
      }
    }
  }

  @Test("an explicit window admits continuous reconstruction; inversion alone cannot relax an integral VOI")
  func fractionalApplicability() throws {
    let source = try source()
    let original = try definition(source, mapping: .lookupTable(.init(
      table: .init(inputOrigin: 0, inputStep: 1, values: [0, 1], interpolation: .nearest),
      outputRange: .normalized)), input: .integralSourceSamples)
    let inverse = try original.applying(.init(windowLevel: nil, isInverted: true))
    let changed = try original.applying(.init(
      windowLevel: .init(centre: 0.5, width: 1, function: .linearExact), isInverted: false))
    for mode in MedicalReformatMode.allCases {
      let plan = try plan(source, mode: mode)
      #expect(throws: MedicalPlanePresentationRefusal.integralReformatInputUnproven) {
        try inverse.resolve(for: plan, response: .uncalibratedGrayscale(.linearSRGB))
      }
      let resolved = try changed.resolve(for: plan, response: .uncalibratedGrayscale(.linearSRGB))
      #expect(resolved.mapping == .intensity(changed.pipeline))
      #expect(resolved.planIdentity == plan.contentIdentity)
    }
    let sampled = try ScalarGridSampling.execute(plan(source).request,
      budget: .init(maximumOutputBytes: 128, maximumSampleCount: 1))
    #expect(try changed.pipeline.apply(to: #require(sampled.samples[0]).value) == 0.5)
  }

  @Test("adjusted presentations retain both source and calibrated-value authority")
  func sourceBinding() throws {
    let source = try source()
    let original = try definition(source, mapping: .window(.init(centre: 0, width: 2, function: .linearExact)))
    let changed = try original.applying(.init(
      windowLevel: .init(centre: 1, width: 2, function: .linearExact), isInverted: true))
    let foreignPlan = try plan(self.source(identifier: 5))
    #expect(throws: MedicalPlanePresentationRefusal.sourceMismatch) {
      try changed.resolve(for: foreignPlan, response: .uncalibratedGrayscale(.linearSRGB))
    }
    let otherValues = try MedicalReformatSource(field: source.field,
      coordinateSpaceIdentity: source.coordinateSpaceIdentity, convention: source.convention,
      valuePipeline: .init(inputDomain: source.valuePipeline.inputDomain, outputDomain: source.valuePipeline.outputDomain,
        transform: .affine(.init(scale: 2, offset: 0))))
    let changedPlan = try plan(otherValues)
    #expect(throws: MedicalPlanePresentationRefusal.valuePipelineMismatch) {
      try changed.resolve(for: changedPlan, response: .uncalibratedGrayscale(.linearSRGB))
    }
    #expect(try original.applying(.init(windowLevel: changed.windowLevel, isInverted: true)) == changed)
  }

  @Test("window descriptions and validation preserve the selected Core function without defaults or clamps")
  func windowContract() throws {
    let source = try source()
    for function in [WindowFunction.linear, .linearExact, .sigmoid] {
      let level = try MedicalWindowLevel(centre: 40, width: 80, function: function)
      let original = try definition(source, mapping: .window(.init(centre: 0, width: 2, function: .linearExact)))
      let changed = try original.applying(.init(windowLevel: level, isInverted: false))
      #expect(changed.windowLevel == level)
      #expect(try changed.pipeline.apply(to: 40) == WindowMapping(centre: 40, width: 80, function: function).apply(to: 40))
    }
    #expect(throws: ScalarPresentationContractError.invalidWindowWidth) {
      try MedicalWindowLevel(centre: 0, width: 0.5, function: .linear)
    }
    for function in [WindowFunction.linearExact, .sigmoid] {
      _ = try MedicalWindowLevel(centre: 0, width: 0.5, function: function)
      #expect(throws: ScalarPresentationContractError.invalidWindowWidth) {
        try MedicalWindowLevel(centre: 0, width: 0, function: function)
      }
    }
    #expect(throws: ScalarPresentationContractError.nonFiniteWindow) {
      try MedicalWindowLevel(centre: .nan, width: 2, function: .linearExact)
    }
    let lookup = try definition(source, mapping: .lookupTable(.init(
      table: .init(inputOrigin: 0, inputStep: 1, values: [0, 1], interpolation: .nearest), outputRange: .normalized)))
    #expect(lookup.windowLevel == nil)
  }

  @Test("an explicit window needs no source VOI and retains independently interpreted output behavior")
  func explicitWindowWithoutAlternative() throws {
    let source = try source()
    let level = try MedicalWindowLevel(centre: 0.5, width: 1, function: .linearExact)
    let inverted = try MedicalPlanePresentation(source: source, windowLevel: level,
      outputStyle: .polarity(.lowValuesBright))
    #expect(try inverted.pipeline.apply(to: 0) == 1)
    #expect(try inverted.pipeline.apply(to: 1) == 0)
    let table = try ScalarLookupDisplayMapping(table: .init(inputOrigin: 0, inputStep: 0.5,
      values: [0.1, 0.8, 0.3], interpolation: .nearest), outputRange: .normalized)
    let tabular = try MedicalPlanePresentation(source: source, windowLevel: level, outputStyle: .lookupTable(table))
    #expect(tabular.pipeline.postLookup == table)
    #expect(try tabular.pipeline.apply(to: 0.5) == 0.8)
    let resolved = try tabular.resolve(for: plan(source), response: .uncalibratedGrayscale(.linearSRGB))
    #expect(resolved.sourceFieldIdentity == source.field.fieldIdentity)
    #expect(resolved.definitionIdentity == tabular.contentIdentity)
    let invalid = try ScalarLookupDisplayMapping(table: .init(inputOrigin: 0, inputStep: 1,
      values: [0, 255], interpolation: .nearest), outputRange: .init(lowerBound: 0, upperBound: 255))
    #expect(throws: MedicalPlanePresentationRefusal.normalizedPresentationOutputRequired) {
      try MedicalPlanePresentation(source: source, windowLevel: level, outputStyle: .lookupTable(invalid))
    }
  }

  private func definition(_ source: MedicalReformatSource, mapping: ScalarDisplayMapping,
    post: ScalarLookupDisplayMapping? = nil, input: MedicalPlanePresentationInput = .continuousScalar
  ) throws -> MedicalPlanePresentation {
    try .init(source: source, pipeline: .init(mapping: mapping, postLookup: post), inputContract: input)
  }

  private func plan(_ source: MedicalReformatSource, mode: MedicalReformatMode = .slice) throws -> MedicalReformatPlan {
    try .init(source: source, prescription: .radiological(.axial,
      firstCenter: .init(x: 0, y: 0, z: 0.5), columns: 1, rows: 1, columnSpacingMM: 1, rowSpacingMM: 1,
      coordinateSpaceIdentity: source.coordinateSpaceIdentity, convention: source.convention),
      slab: .init(mode: mode, thicknessMM: mode == .slice ? 0 : 1, maximumSampleSpacingMM: 1, maximumSamples: 2),
      interpolation: .linear)
  }

  private func source(identifier: UInt8 = 1) throws -> MedicalReformatSource {
    let dimensions = try VolumeDimensions(x: 1, y: 1, z: 2)
    let volume = try NativeScalarVolume(storage: ImmutableByteStorage(copying: [0, 1], budget: .init(maximumBytes: 2)),
      layout: .init(dimensions: dimensions, encoding: .unsignedInteger8, components: [.scalar]),
      byteOrder: .littleEndian, significantBits: .fullWidth(for: .unsignedInteger8),
      calibration: .init(slope: 1, intercept: 0), polarity: .lowValuesDark,
      geometry: .init(dimensions: dimensions, origin: .init(x: 0, y: 0, z: 0),
        xDirection: .init(x: 1, y: 0, z: 0), yDirection: .init(x: 0, y: 1, z: 0),
        zDirection: .init(x: 0, y: 0, z: 1), spacing: .init(x: 1, y: 1, z: 1), requiring: .rightHanded),
      sourceIdentity: .init(domain: .init("voxelia.validation.window-adjustment.v1"), canonicalPayload: [identifier]))
    let domain = try MedicalScalarValueIdentityLibrary.computedTomographyHounsfieldDescriptor(provenance: nil)
    return try .init(field: .init(sourceVolume: volume), coordinateSpaceIdentity: .init(
      domain: .init("voxelia.validation.window-adjustment.space.v1"), canonicalPayload: [1]),
      convention: .leftPosteriorSuperior, valuePipeline: .init(inputDomain: domain,
        outputDomain: domain, transform: .affine(.init(scale: 1, offset: 0))))
  }
}
