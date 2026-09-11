// SPDX-License-Identifier: MIT

import Testing
import VoxeliaCore
import VoxeliaImaging
import VoxeliaRendering
import VoxeliaSpatial
import VoxeliaStorage

@testable import VoxeliaMedical

@Suite("Medical normalized display palettes")
struct MedicalPlaneColorPaletteTests {
  @Test(
    "Versioned palette quarter points match independent colour probes",
    arguments: MedicalPlaneColorPalette.allCases)
  func analyticColors(_ palette: MedicalPlaneColorPalette) throws {
    let pipeline = try ScalarDisplayPipeline(
      mapping: .window(.init(centre: 0.5, width: 1, function: .linearExact)))
    let mapping = try palette.mapping(after: pipeline)
    for index in 0..<5 {
      try compare(mapping, scalar: Double(index) / 4, expected: probes(palette)[index])
    }
    #expect(palette.definitionVersion == "1.0.0" && palette.rawValue.hasSuffix(".v1"))
    #expect(palette.colorEncoding == .iecSRGB && palette.licenseIdentifier == "MIT")
    #expect(
      !palette.attribution.isEmpty && !palette.intendedMeaning.isEmpty
        && !palette.displayName.isEmpty)
    #expect(Set(MedicalPlaneColorPalette.allCases.map(\.rawValue)).count == 4)
  }

  @Test("Source output LUT and reader inversion precede colour without changing source authority")
  func sourceLookup() throws {
    let source = try source()
    let pipeline = try ScalarDisplayPipeline(
      mapping: .window(
        .init(
          centre: 2, width: 4,
          function: .linearExact, outputRange: .init(lowerBound: 0, upperBound: 4))),
      postLookup: .init(
        table: .init(
          inputOrigin: 0, inputStep: 1,
          values: [0.5, 0.25, 1, 0, 0.75], interpolation: .linear), outputRange: .normalized))
    let definition = try MedicalPlanePresentation(
      source: source, pipeline: pipeline, inputContract: .continuousScalar)
    let plan = try plan(source, mode: .slice, interpolation: .linear)
    let order = [2, 1, 4, 0, 3]
    for palette in MedicalPlaneColorPalette.allCases {
      for inverted in [false, true] {
        let adjusted = try definition.applying(.init(windowLevel: nil, isInverted: inverted))
        let result = try adjusted.resolve(for: plan, response: .uncalibratedPalette(palette))
        guard case .rgb(let mapping) = result.mapping else {
          Issue.record("Palette must resolve to Core RGB")
          return
        }
        for index in 0..<5 {
          try compare(
            mapping, scalar: Double(index),
            expected: probes(palette)[inverted ? 4 - order[index] : order[index]])
        }
        #expect(mapping.red.postLookup == adjusted.pipeline.postLookup)
        #expect(
          result.sourceFieldIdentity == source.field.fieldIdentity
            && result.planIdentity == plan.contentIdentity)
        #expect(result.inputValueDomain == source.valuePipeline.outputDomain)
        #expect(
          result.definitionIdentity == adjusted.contentIdentity
            && result.mappingColorEncoding == .iecSRGB)
      }
    }
  }

  @Test("Palette selection retains source, value-pipeline and integral reconstruction refusals")
  func applicability() throws {
    let source = try source()
    let window = try MedicalWindowLevel(centre: 0.5, width: 1, function: .linearExact)
    let definition = try MedicalPlanePresentation(
      source: source, windowLevel: window, outputStyle: .polarity(.lowValuesDark))
    let foreign = try plan(self.source(identifier: 9), mode: .slice, interpolation: .nearest)
    let changed = try MedicalReformatSource(
      field: source.field, coordinateSpaceIdentity: source.coordinateSpaceIdentity,
      convention: source.convention,
      valuePipeline: .init(
        inputDomain: source.valuePipeline.inputDomain,
        outputDomain: source.valuePipeline.outputDomain,
        transform: .affine(.init(scale: 2, offset: 0))))
    let changedPlan = try plan(changed, mode: .slice, interpolation: .nearest)
    let integral = try MedicalPlanePresentation(
      source: source, pipeline: definition.pipeline, inputContract: .integralSourceSamples)
    for palette in MedicalPlaneColorPalette.allCases {
      #expect(throws: MedicalPlanePresentationRefusal.sourceMismatch) {
        try definition.resolve(for: foreign, response: .uncalibratedPalette(palette))
      }
      #expect(throws: MedicalPlanePresentationRefusal.valuePipelineMismatch) {
        try definition.resolve(for: changedPlan, response: .uncalibratedPalette(palette))
      }
      for mode in MedicalReformatMode.allCases {
        let plan = try plan(source, mode: mode, interpolation: .linear)
        _ = try definition.resolve(for: plan, response: .uncalibratedPalette(palette))
        #expect(throws: MedicalPlanePresentationRefusal.integralReformatInputUnproven) {
          try integral.resolve(for: plan, response: .uncalibratedPalette(palette))
        }
      }
    }
  }

  @Test("Individual frames retain exact frame binding through colour resolution")
  func frameBinding() throws {
    let original = try source()
    func frame(_ identifier: UInt8) throws -> MedicalImageFrameSource {
      try .init(
        frame: .init(
          identity: identity(identifier), plane: .init(field: original.field, zIndex: 0)),
        valuePipeline: original.valuePipeline, displayPixelAspectRatio: 1, pixelSpacing: nil,
        patientPlane: nil)
    }
    let source = try frame(7)
    let other = try frame(8)
    let plan = try MedicalImageFramePlan(
      source: source,
      viewport: .init(source: source, columns: 1, rows: 1), interpolation: .nearest)
    let foreign = try MedicalImageFramePlan(
      source: other,
      viewport: .init(source: other, columns: 1, rows: 1), interpolation: .nearest)
    let definition = try MedicalPlanePresentation(
      source: source,
      windowLevel: .init(centre: 0.5, width: 1, function: .linearExact),
      outputStyle: .polarity(.lowValuesDark))
    for palette in MedicalPlaneColorPalette.allCases {
      let result = try definition.resolve(for: plan, response: .uncalibratedPalette(palette))
      #expect(
        result.planIdentity == plan.contentIdentity
          && result.sourceFieldIdentity == original.field.fieldIdentity)
      #expect(throws: MedicalPlanePresentationRefusal.sourceMismatch) {
        try definition.resolve(for: foreign, response: .uncalibratedPalette(palette))
      }
    }
  }

  @Test("Existing final scalar responses survive window/inversion and refuse a fourth stage")
  func finalResponseAuthority() throws {
    let source = try source()
    let pipeline = try ScalarDisplayPipeline(
      mapping: .window(.init(centre: 0.5, width: 1, function: .linearExact)),
      outputMapping: .window(
        .init(centre: 0.5, width: 1, function: .linearExact, polarity: .lowValuesBright)))
    let definition = try MedicalPlanePresentation(
      source: source, pipeline: pipeline, inputContract: .continuousScalar)
    let changed = try definition.applying(
      .init(windowLevel: .init(centre: 1, width: 2, function: .linearExact), isInverted: false))
    #expect(changed.pipeline.outputMapping == pipeline.outputMapping)
    #expect(abs(try changed.pipeline.apply(to: 0.5) - 0.75) < 1e-12)
    let inverted = try definition.applying(.init(windowLevel: nil, isInverted: true))
    #expect(abs(try inverted.pipeline.apply(to: 0.25) - 0.25) < 1e-12)
    let plan = try plan(source, mode: .slice, interpolation: .nearest)
    _ = try inverted.resolve(for: plan, response: .uncalibratedGrayscale(.linearSRGB))
    for palette in MedicalPlaneColorPalette.allCases {
      #expect(throws: MedicalPlaneColorPaletteRefusal.responseCompositionUnavailable) {
        try definition.resolve(for: plan, response: .uncalibratedPalette(palette))
      }
    }
  }

  private func probes(_ palette: MedicalPlaneColorPalette) -> [[Double]] {
    switch palette {
    case .hotIron: [[0, 0, 0], [0.75, 0, 0], [1, 0.5, 0], [1, 1, 0.25], [1, 1, 1]]
    case .spectrum: [[0, 0, 1], [0, 1, 1], [0, 1, 0], [1, 1, 0], [1, 0, 0]]
    case .coolWarm:
      [
        [0.18, 0.32, 0.95], [0.49, 0.56, 0.875], [0.8, 0.8, 0.8], [0.9, 0.49, 0.49],
        [1, 0.18, 0.18],
      ]
    case .bone:
      [
        [0, 0, 0], [0.265, 0.245, 0.205], [0.53, 0.49, 0.41], [0.795, 0.735, 0.615],
        [1, 0.98, 0.82],
      ]
    }
  }

  private func compare(_ mapping: ScalarPlaneRGBMapping, scalar: Double, expected: [Double]) throws
  {
    let actual = try ScalarPlaneMapping.rgb(mapping).apply(to: scalar)
    #expect(abs(actual.red - expected[0]) < 1e-12)
    #expect(abs(actual.green - expected[1]) < 1e-12)
    #expect(abs(actual.blue - expected[2]) < 1e-12)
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
