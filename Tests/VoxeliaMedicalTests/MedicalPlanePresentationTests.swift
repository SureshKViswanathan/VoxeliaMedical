// SPDX-License-Identifier: MIT

import Testing
import VoxeliaCore
import VoxeliaImaging
import VoxeliaMedical
import VoxeliaRendering
import VoxeliaSpatial
import VoxeliaStorage

@Suite("Medical plane presentation applicability")
struct MedicalPlanePresentationTests {
  @Test("continuous alternatives preserve linear reconstruction and every slab mode")
  func continuousPlans() throws {
    let source = try source()
    let definition = try definition(source, input: .continuousScalar)
    for mode in MedicalReformatMode.allCases {
      let plan = try plan(source, mode: mode, interpolation: .linear)
      for encoding in [RenderColorEncoding.linearSRGB, .iecSRGB] {
        let resolved = try definition.resolve(for: plan, response: .uncalibratedGrayscale(encoding))
        #expect(resolved.sourceFieldIdentity == source.field.fieldIdentity)
        #expect(resolved.planIdentity == plan.contentIdentity)
        #expect(resolved.definitionIdentity == definition.contentIdentity)
        #expect(resolved.mapping == .intensity(definition.pipeline))
        #expect(resolved.mappingColorEncoding == encoding)
      }
    }
  }

  @Test("integral source promise refuses fractional reconstruction and multi-sample means")
  func fractionalPlansRefuse() throws {
    let source = try source()
    let definition = try definition(source, input: .integralSourceSamples)
    for mode in MedicalReformatMode.allCases {
      let plan = try plan(source, mode: mode, interpolation: .linear)
      #expect(throws: MedicalPlanePresentationRefusal.integralReformatInputUnproven) {
        try definition.resolve(for: plan, response: .uncalibratedGrayscale(.linearSRGB))
      }
    }
    let average = try plan(source, mode: .averageIntensity, interpolation: .nearest)
    #expect(throws: MedicalPlanePresentationRefusal.integralReformatInputUnproven) {
      try definition.resolve(for: average, response: .uncalibratedGrayscale(.linearSRGB))
    }
    let midpoint = try plan(source, mode: .slice, interpolation: .linear)
    let result = try ScalarGridSampling.execute(
      midpoint.request, budget: .init(maximumOutputBytes: 128, maximumSampleCount: 1))
    #expect(try #require(result.samples[0]).value == 0.5)
  }

  @Test("nearest slice and extrema preserve source integrality without changing plans")
  func integralPlansResolve() throws {
    let source = try source()
    let definition = try definition(source, input: .integralSourceSamples)
    for mode in [MedicalReformatMode.slice, .maximumIntensity, .minimumIntensity] {
      let plan = try plan(source, mode: mode, interpolation: .nearest)
      let resolved = try definition.resolve(
        for: plan, response: .uncalibratedGrayscale(.linearSRGB))
      #expect(resolved.planIdentity == plan.contentIdentity)
      #expect(plan.request.interpolation == .nearest)
    }
    let oneSampleMean = try plan(
      source, mode: .averageIntensity, interpolation: .nearest, thickness: 0)
    _ = try definition.resolve(for: oneSampleMean, response: .uncalibratedGrayscale(.linearSRGB))
  }

  @Test("source and value-pipeline substitution cannot reuse an alternative")
  func exactBinding() throws {
    let source = try source()
    let definition = try definition(source, input: .continuousScalar)
    let otherSource = try self.source(identifier: 7)
    let foreign = try plan(otherSource, mode: .slice, interpolation: .nearest)
    #expect(throws: MedicalPlanePresentationRefusal.sourceMismatch) {
      try definition.resolve(for: foreign, response: .uncalibratedGrayscale(.linearSRGB))
    }
    let changedValues = try MedicalReformatSource(
      field: source.field, coordinateSpaceIdentity: source.coordinateSpaceIdentity,
      convention: source.convention,
      valuePipeline: .init(
        inputDomain: source.valuePipeline.inputDomain,
        outputDomain: source.valuePipeline.outputDomain,
        transform: .affine(.init(scale: 2, offset: 0))))
    let substituted = try plan(changedValues, mode: .slice, interpolation: .nearest)
    #expect(throws: MedicalPlanePresentationRefusal.valuePipelineMismatch) {
      try definition.resolve(for: substituted, response: .uncalibratedGrayscale(.linearSRGB))
    }
  }

  @Test("alternative identity binds input applicability and rejects non-normalized output")
  func definitionContract() throws {
    let source = try source()
    let continuous = try definition(source, input: .continuousScalar)
    let integral = try definition(source, input: .integralSourceSamples)
    #expect(continuous.contentIdentity != integral.contentIdentity)
    #expect(
      try definition(source, input: .continuousScalar).contentIdentity == continuous.contentIdentity
    )
    let mapping = try ScalarDisplayPipeline(
      mapping: .window(
        .init(
          centre: 0, width: 2, function: .linearExact,
          outputRange: .init(lowerBound: 0, upperBound: 255))))
    #expect(throws: MedicalPlanePresentationRefusal.normalizedPresentationOutputRequired) {
      try MedicalPlanePresentation(
        source: source, pipeline: mapping, inputContract: .continuousScalar)
    }
    #expect(Set(MedicalPlanePresentationRefusal.allCases.map(\.rawValue)).count == 5)
  }

  @Test("source-sample applicability preserves fractional calibration without an integral promise")
  func fractionalSourceSamples() throws {
    let original = try source()
    let source = try MedicalReformatSource(
      field: original.field, coordinateSpaceIdentity: original.coordinateSpaceIdentity,
      convention: original.convention,
      valuePipeline: .init(
        inputDomain: original.valuePipeline.inputDomain,
        outputDomain: original.valuePipeline.outputDomain,
        transform: .affine(.init(scale: 0.5, offset: 0.25))))
    let definition = try definition(source, input: .sourceSamples)
    #expect(definition.inputContract == .sourceSamples)
    #expect(
      try definition.contentIdentity
        != self.definition(source, input: .integralSourceSamples).contentIdentity)
    for mode in [MedicalReformatMode.slice, .maximumIntensity, .minimumIntensity] {
      let plan = try plan(source, mode: mode, interpolation: .nearest)
      let resolved = try definition.resolve(
        for: plan, response: .uncalibratedGrayscale(.linearSRGB))
      #expect(resolved.planIdentity == plan.contentIdentity)
      #expect(plan.request.interpolation == .nearest)
    }
    let slice = try plan(source, mode: .slice, interpolation: .nearest)
    let sampled = try ScalarGridSampling.execute(
      slice.request,
      budget: .init(maximumOutputBytes: 128, maximumSampleCount: 1))
    #expect(try #require(sampled.samples[0]).value == 0.75)
    for mode in MedicalReformatMode.allCases {
      let plan = try plan(source, mode: mode, interpolation: .linear)
      #expect(throws: MedicalPlanePresentationRefusal.sourceSampleInputUnproven) {
        try definition.resolve(for: plan, response: .uncalibratedGrayscale(.linearSRGB))
      }
    }
    let average = try plan(source, mode: .averageIntensity, interpolation: .nearest)
    #expect(throws: MedicalPlanePresentationRefusal.sourceSampleInputUnproven) {
      try definition.resolve(for: average, response: .uncalibratedGrayscale(.linearSRGB))
    }
    let single = try plan(source, mode: .averageIntensity, interpolation: .nearest, thickness: 0)
    _ = try definition.resolve(for: single, response: .uncalibratedGrayscale(.linearSRGB))
    let wrongValues = try plan(original, mode: .slice, interpolation: .nearest)
    #expect(throws: MedicalPlanePresentationRefusal.valuePipelineMismatch) {
      try definition.resolve(for: wrongValues, response: .uncalibratedGrayscale(.linearSRGB))
    }
    let foreign = try plan(self.source(identifier: 7), mode: .slice, interpolation: .nearest)
    #expect(throws: MedicalPlanePresentationRefusal.sourceMismatch) {
      try definition.resolve(for: foreign, response: .uncalibratedGrayscale(.linearSRGB))
    }
  }

  @Test("only explicit window replacement relaxes the fractional source-sample contract")
  func sourceSampleAdjustment() throws {
    let source = try source()
    let original = try MedicalPlanePresentation(
      source: source,
      pipeline: .init(
        mapping: .lookupTable(
          .init(
            table: .init(inputOrigin: 0, inputStep: 1, values: [0, 1], interpolation: .nearest),
            outputRange: .normalized))), inputContract: .sourceSamples)
    let inverse = try original.applying(.init(windowLevel: nil, isInverted: true))
    #expect(inverse.inputContract == .sourceSamples)
    #expect(try inverse.applying(.init(windowLevel: nil, isInverted: true)) == original)
    let linear = try plan(source, mode: .slice, interpolation: .linear)
    #expect(throws: MedicalPlanePresentationRefusal.sourceSampleInputUnproven) {
      try inverse.resolve(for: linear, response: .uncalibratedGrayscale(.linearSRGB))
    }
    let window = try original.applying(
      .init(
        windowLevel: .init(centre: 0.5, width: 1, function: .linearExact), isInverted: false))
    #expect(window.inputContract == .continuousScalar)
    #expect(window.sourceFieldIdentity == original.sourceFieldIdentity)
    #expect(window.valuePipelineIdentity == original.valuePipelineIdentity)
    _ = try window.resolve(for: linear, response: .uncalibratedGrayscale(.linearSRGB))
    #expect(try original.applying(.identity) == original)
  }

  private func definition(_ source: MedicalReformatSource, input: MedicalPlanePresentationInput)
    throws
    -> MedicalPlanePresentation
  {
    try .init(
      source: source,
      pipeline: .init(
        mapping: .window(
          .init(
            centre: 0.5, width: 1, function: .linearExact))), inputContract: input)
  }

  private func plan(
    _ source: MedicalReformatSource, mode: MedicalReformatMode,
    interpolation: ScalarInterpolation, thickness: Double? = nil
  ) throws -> MedicalReformatPlan {
    try .init(
      source: source,
      prescription: .radiological(
        .axial, firstCenter: .init(x: 0, y: 0, z: 0.5), columns: 1, rows: 1,
        columnSpacingMM: 1, rowSpacingMM: 1,
        coordinateSpaceIdentity: source.coordinateSpaceIdentity,
        convention: source.convention),
      slab: .init(
        mode: mode, thicknessMM: thickness ?? (mode == .slice ? 0 : 1),
        maximumSampleSpacingMM: 1, maximumSamples: 2), interpolation: interpolation)
  }

  private func source(identifier: UInt8 = 1) throws -> MedicalReformatSource {
    let dimensions = try VolumeDimensions(x: 1, y: 1, z: 2)
    let volume = try NativeScalarVolume(
      storage: ImmutableByteStorage(copying: [0, 1], budget: .init(maximumBytes: 2)),
      layout: .init(dimensions: dimensions, encoding: .unsignedInteger8, components: [.scalar]),
      byteOrder: .littleEndian, significantBits: .fullWidth(for: .unsignedInteger8),
      calibration: .init(slope: 1, intercept: 0), polarity: .lowValuesDark,
      geometry: .init(
        dimensions: dimensions, origin: .init(x: 0, y: 0, z: 0),
        xDirection: .init(x: 1, y: 0, z: 0), yDirection: .init(x: 0, y: 1, z: 0),
        zDirection: .init(x: 0, y: 0, z: 1), spacing: .init(x: 1, y: 1, z: 1),
        requiring: .rightHanded), sourceIdentity: identity(identifier))
    let domain = try MedicalScalarValueIdentityLibrary.computedTomographyHounsfieldDescriptor(
      provenance: nil)
    return try .init(
      field: .init(sourceVolume: volume), coordinateSpaceIdentity: identity(2),
      convention: .leftPosteriorSuperior,
      valuePipeline: .init(
        inputDomain: domain, outputDomain: domain,
        transform: .affine(.init(scale: 1, offset: 0))))
  }

  private func identity(_ value: UInt8) throws -> VoxeliaOpaqueIdentity {
    try .init(domain: .init("voxelia.validation.plane-presentation.v1"), canonicalPayload: [value])
  }
}
