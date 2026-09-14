// SPDX-License-Identifier: MIT

import Testing
import VoxeliaCore
import VoxeliaImaging
import VoxeliaMedical
import VoxeliaRendering
import VoxeliaSpatial
import VoxeliaStorage

@Suite("Medical frames without assumed patient geometry")
struct MedicalImageFrameTests {
  @Test("a non-square unlocated image uses shared sampling and explicit windowing")
  func unlocatedDisplay() throws {
    let source = try source(aspect: 2)
    let viewport = try MedicalImageFrameViewport(source: source, columns: 2, rows: 4)
    let plan = try MedicalImageFramePlan(source: source, viewport: viewport, interpolation: .linear)
    let presentation = try presentation(source)
    let resolved = try presentation.resolve(for: plan, response: .uncalibratedGrayscale(.linearSRGB))
    #expect(source.geometry.pixelSpacing == nil && source.geometry.patientPlane == nil)
    #expect(source.geometry.coordinateSpaceIdentity == nil)
    #expect(plan.request.depth.sampleCount == 1 && plan.request.depth.firstOffset == 0)
    #expect(plan.request.grid.columnSpacing == 1 && plan.request.grid.rowSpacing == 0.5)
    #expect(resolved.planIdentity == plan.contentIdentity)
    #expect(resolved.sourceFieldIdentity == source.frame.plane.field.fieldIdentity)
    let sampled = try ScalarGridSampling.execute(plan.request,
      budget: .init(maximumOutputBytes: 4096, maximumSampleCount: 8))
    #expect(sampled.samples.map { $0?.value } == [30, 50, 40, 60, 60, 80, 70, 90])
    let expected = [0.3, 0.5, 0.4, 0.6, 0.6, 0.8, 0.7, 0.9]
    for (index, sample) in sampled.samples.enumerated() {
      #expect(abs(try presentation.pipeline.apply(to: #require(sample).value) - expected[index]) < 1e-12)
    }
    #expect(try source.geometry.edgeLabels(in: viewport) == nil)
  }

  @Test("window adjustment and inversion retain the exact frame authority")
  func adjustedPresentation() throws {
    let source = try source()
    let original = try presentation(source)
    let adjusted = try original.applying(.init(
      windowLevel: .init(centre: 100, width: 200, function: .linearExact), isInverted: true))
    #expect(adjusted.sourceFrameIdentity == source.frame.contentIdentity)
    #expect(adjusted.sourceFieldIdentity == original.sourceFieldIdentity)
    #expect(adjusted.valuePipelineIdentity == original.valuePipelineIdentity)
    #expect(abs(try adjusted.pipeline.apply(to: 50) - 0.75) < 1e-12)
    let plan = try plan(source, interpolation: .linear)
    #expect(try adjusted.resolve(for: plan, response: .uncalibratedGrayscale(.iecSRGB)).planIdentity == plan.contentIdentity)
    #expect(try original.applying(.identity) == original)
  }

  @Test("discrete presentation applicability is shared with reformatting")
  func integralApplicability() throws {
    let source = try source()
    let candidate = try presentation(source, input: .integralSourceSamples)
    let nearest = try plan(source, interpolation: .nearest)
    _ = try candidate.resolve(for: nearest, response: .uncalibratedGrayscale(.linearSRGB))
    let linear = try plan(source, interpolation: .linear)
    #expect(throws: MedicalPlanePresentationRefusal.integralReformatInputUnproven) {
      try candidate.resolve(for: linear, response: .uncalibratedGrayscale(.linearSRGB))
    }
    let explicitWindow = try candidate.applying(.init(
      windowLevel: .init(centre: 50, width: 100, function: .linearExact), isInverted: false))
    _ = try explicitWindow.resolve(for: linear, response: .uncalibratedGrayscale(.linearSRGB))
  }

  @Test("different frames sharing one field cannot reuse frame-specific presentations")
  func frameAndValueBinding() throws {
    let first = try source(depth: 2)
    let secondFrame = try ScalarImageFrame(identity: identity(8),
      plane: NativeScalarPlane(field: first.frame.plane.field, zIndex: 1))
    let second = try MedicalImageFrameSource(frame: secondFrame,
      valuePipeline: first.valuePipeline, displayPixelAspectRatio: 1)
    let definition = try presentation(first)
    #expect(first.frame.plane.field.fieldIdentity == second.frame.plane.field.fieldIdentity)
    #expect(throws: MedicalPlanePresentationRefusal.sourceMismatch) {
      try definition.resolve(for: plan(second, interpolation: .nearest), response: .uncalibratedGrayscale(.linearSRGB))
    }
    #expect(throws: MedicalImageFrameRefusal.sourceMismatch) {
      try MedicalImageFramePlan(source: second,
        viewport: MedicalImageFrameViewport(source: first, columns: 2, rows: 2), interpolation: .nearest)
    }
    let changedValues = try MedicalImageFrameSource(frame: first.frame,
      valuePipeline: .init(inputDomain: first.valuePipeline.inputDomain,
        outputDomain: first.valuePipeline.outputDomain, transform: .affine(.init(scale: 3, offset: 0))),
      displayPixelAspectRatio: 1)
    #expect(throws: MedicalPlanePresentationRefusal.valuePipelineMismatch) {
      try definition.resolve(for: plan(changedValues, interpolation: .nearest), response: .uncalibratedGrayscale(.linearSRGB))
    }
  }

  @Test("a derivative cannot be promoted to an original image frame")
  func originalSamplesRequired() throws {
    let original = try source()
    let field = try original.frame.plane.field.deriving(original.frame.plane.field.volume, operation: identity(7))
    let derived = try ScalarImageFrame(identity: identity(8), plane: NativeScalarPlane(field: field, zIndex: 0))
    #expect(throws: MedicalImageFrameRefusal.originalSourceRequired) {
      try MedicalImageFrameSource(frame: derived, valuePipeline: original.valuePipeline, displayPixelAspectRatio: 1)
    }
  }

  @Test("display and pixel locations remain available without metric or patient evidence")
  func missingGeometryRefusesOnlyDependentOperations() throws {
    let source = try source()
    let location = try source.geometry.location(at: .zero)
    #expect(throws: MedicalImageFrameRefusal.metricGeometryUnavailable) {
      try source.geometry.distance(from: location, to: location)
    }
    #expect(throws: MedicalImageFrameRefusal.patientGeometryUnavailable) {
      try source.geometry.patientPosition(at: location)
    }
    let viewport = try MedicalImageFrameViewport(source: source, columns: 4, rows: 4)
    let pixel = try source.geometry.project(location, into: viewport)
    #expect(try source.geometry.location(at: pixel, in: viewport) == location)
  }

  @Test("physical distance uses declared spacing independently of display aspect")
  func metricDistance() throws {
    let spacing = try MedicalImagePixelSpacing(rowMillimetres: 3, columnMillimetres: 2,
      calibration: .sourceDeclared)
    let source = try source(columns: 4, rows: 4, aspect: 7, spacing: spacing)
    let start = try source.geometry.location(at: .zero)
    let end = try source.geometry.location(at: .init(x: 1.5, y: 4.0 / 3))
    let measured = try source.geometry.distance(from: start, to: end, coordinateStandardUncertaintyMM: 0.2)
    #expect(abs(measured.measurement.value - 5) < 1e-12)
    #expect(measured.measurement.unit == .millimeter)
    #expect(abs(measured.measurement.standardUncertainty - 0.08.squareRoot()) < 1e-12)
    #expect(measured.calibration == .sourceDeclared)
    #expect(source.geometry.patientPlane == nil)
    #expect(throws: MedicalContractError.negativeUncertainty) {
      try source.geometry.distance(from: start, to: end, coordinateStandardUncertaintyMM: -1)
    }
  }

  @Test("patient locations retain optional registration and invalidate changed geometry")
  func patientCoordinates() throws {
    let spacing = try MedicalImagePixelSpacing(rowMillimetres: 3, columnMillimetres: 2,
      calibration: .geometricCorrection)
    let patient = try patientPlane()
    let source = try source(columns: 4, rows: 4, spacing: spacing, patient: patient)
    let location = try source.geometry.location(at: .init(x: 1, y: 1))
    let position = try source.geometry.patientPosition(at: location)
    #expect(try position.position == FinitePoint3D(x: 12, y: 23, z: 30))
    #expect(position.coordinateSpaceIdentity == nil)
    #expect(try position.convention == .leftPosteriorSuperior)
    let registered = try MedicalImageFrameSource(frame: source.frame, valuePipeline: source.valuePipeline,
      displayPixelAspectRatio: 1, pixelSpacing: spacing, patientPlane: patient, coordinateSpaceIdentity: identity(9))
    #expect(registered.geometry.contentIdentity != source.geometry.contentIdentity)
    #expect(throws: MedicalImageFrameRefusal.sourceMismatch) { try registered.geometry.patientPosition(at: location) }
    let bound = try registered.geometry.location(at: location.pixel)
    #expect(try registered.geometry.patientPosition(at: bound).coordinateSpaceIdentity == identity(9))
  }

  @Test("orientation follows output axes even when metric spacing is unavailable")
  func orientation() throws {
    let source = try source(patient: patientPlane())
    let expected: [(AnatomicalDirection, AnatomicalDirection)] = [
      (.left, .posterior), (.anterior, .left), (.right, .anterior), (.posterior, .right)]
    for (index, turn) in ScalarPlaneQuarterTurn.allCases.enumerated() {
      let viewport = try MedicalImageFrameViewport(source: source, columns: 8, rows: 8, quarterTurn: turn)
      let labels = try #require(try source.geometry.edgeLabels(in: viewport))
      #expect(labels.right.directions == [expected[index].0])
      #expect(labels.bottom.directions == [expected[index].1])
    }
    let reflected = try MedicalImageFrameViewport(source: source, columns: 8, rows: 8, reflectColumns: true)
    #expect(try source.geometry.edgeLabels(in: reflected)?.right.directions == [.right])
    let location = try source.geometry.location(at: .zero)
    #expect(throws: MedicalImageFrameRefusal.metricGeometryUnavailable) {
      try source.geometry.patientPosition(at: location)
    }
  }

  @Test("source picking and measurement projections follow zoom and transforms")
  func transformedPicking() throws {
    let source = try source(columns: 4, rows: 4)
    let location = try source.geometry.location(at: .init(x: 1.5, y: 1.5))
    for turn in ScalarPlaneQuarterTurn.allCases {
      let viewport = try MedicalImageFrameViewport(source: source, columns: 400, rows: 300,
        magnification: 2, translation: .init(x: 3, y: -7), quarterTurn: turn, reflectColumns: true)
      let pixel = try source.geometry.project(location, into: viewport)
      let back = try source.geometry.location(at: pixel, in: viewport)
      #expect(abs(back.pixel.x - location.pixel.x) < 1e-12 && abs(back.pixel.y - location.pixel.y) < 1e-12)
    }
    let letterboxed = try MedicalImageFrameViewport(source: source, columns: 8, rows: 4)
    #expect(throws: MedicalImageFrameRefusal.outsideImage) {
      try source.geometry.location(at: .zero, in: letterboxed)
    }
    #expect(throws: MedicalImageFrameRefusal.outsideImage) { try source.geometry.location(at: .init(x: 3.5, y: 0)) }
  }

  @Test("singleton zero spacing remains explicit and does not invent subpixel width")
  func singletonGeometry() throws {
    let spacing = try MedicalImagePixelSpacing(rowMillimetres: 0, columnMillimetres: 2,
      calibration: .referenceObjectCalibration)
    let source = try source(columns: 4, rows: 1, spacing: spacing)
    let start = try source.geometry.location(at: .zero)
    let end = try source.geometry.location(at: .init(x: 1, y: 0))
    #expect(try source.geometry.distance(from: start, to: end).measurement.value == 2)
    let subpixel = try source.geometry.location(at: .init(x: 1, y: 0.25))
    #expect(throws: MedicalImageFrameRefusal.singletonExtentUnknown) {
      try source.geometry.distance(from: start, to: subpixel)
    }
    #expect(throws: MedicalImageFrameRefusal.invalidPixelSpacing) { try self.source(spacing: spacing) }
  }

  @Test("invalid display aspect and metric inputs refuse before plans are built")
  func invalidEvidence() throws {
    for bad in [0, -1, Double.nan, .infinity, .leastNonzeroMagnitude] {
      #expect(throws: MedicalImageFrameRefusal.invalidDisplayAspect) { try source(aspect: bad) }
    }
    #expect(throws: MedicalImageFrameRefusal.invalidPixelSpacing) {
      try MedicalImagePixelSpacing(rowMillimetres: -1, columnMillimetres: 1, calibration: .sourceDeclared)
    }
  }

  private func presentation(_ source: MedicalImageFrameSource,
    input: MedicalPlanePresentationInput = .continuousScalar) throws -> MedicalPlanePresentation {
    if input == .continuousScalar {
      return try MedicalPlanePresentation(source: source,
        windowLevel: .init(centre: 50, width: 100, function: .linearExact), outputStyle: .polarity(.lowValuesDark))
    }
    return try MedicalPlanePresentation(source: source,
      pipeline: .init(mapping: .window(.init(centre: 50, width: 100, function: .linearExact))),
      inputContract: input)
  }

  private func plan(_ source: MedicalImageFrameSource, interpolation: ScalarInterpolation) throws -> MedicalImageFramePlan {
    try MedicalImageFramePlan(source: source,
      viewport: MedicalImageFrameViewport(source: source, columns: 2, rows: 2), interpolation: interpolation)
  }

  private func patientPlane() throws -> MedicalPatientImagePlane {
    try .init(frame: .init(origin: .init(x: 10, y: 20, z: 30),
      xAxis: .init(x: 1, y: 0, z: 0), yAxis: .init(x: 0, y: 1, z: 0), zAxis: .init(x: 0, y: 0, z: 1)),
      convention: .leftPosteriorSuperior)
  }

  private func identity(_ value: UInt8) throws -> VoxeliaOpaqueIdentity {
    VoxeliaOpaqueIdentity(domain: try VoxeliaDigestDomain("voxelia.validation.medical-image-frame.v1"), canonicalPayload: [value])
  }

  private func source(columns: Int = 2, rows: Int = 2, depth: Int = 1, aspect: Double = 1,
    spacing: MedicalImagePixelSpacing? = nil, patient: MedicalPatientImagePlane? = nil) throws -> MedicalImageFrameSource {
    let dimensions = try VolumeDimensions(x: columns, y: rows, z: depth)
    var bytes: [UInt8] = []
    for index in 0..<(columns * rows * depth) {
      let value = UInt16((index + 1) * 10)
      bytes += [UInt8(truncatingIfNeeded: value), UInt8(truncatingIfNeeded: value >> 8)]
    }
    let volume = try NativeScalarVolume(storage: ImmutableByteStorage(copying: bytes, budget: .init(maximumBytes: bytes.count)),
      layout: .init(dimensions: dimensions, encoding: .unsignedInteger16, components: [.scalar]),
      byteOrder: .littleEndian, significantBits: .fullWidth(for: .unsignedInteger16),
      calibration: .init(slope: 1, intercept: 0), polarity: .lowValuesDark,
      geometry: .init(dimensions: dimensions, origin: .init(x: 0, y: 0, z: 0),
        xDirection: .init(x: 1, y: 0, z: 0), yDirection: .init(x: 0, y: 1, z: 0), zDirection: .init(x: 0, y: 0, z: 1),
        spacing: .init(x: 1, y: 1, z: 1)), sourceIdentity: identity(1))
    let domain = try ScalarValueDomainDescriptor(identity: .init(opaqueIdentity: identity(2)), unit: nil, provenance: nil)
    return try MedicalImageFrameSource(
      frame: ScalarImageFrame(identity: identity(3), plane: NativeScalarPlane(field: ScalarImageField(sourceVolume: volume), zIndex: 0)),
      valuePipeline: .init(inputDomain: domain, outputDomain: domain, transform: .affine(.init(scale: 2, offset: 10))),
      displayPixelAspectRatio: aspect, pixelSpacing: spacing, patientPlane: patient)
  }
}
