// SPDX-License-Identifier: MIT

import Testing
import VoxeliaCore
import VoxeliaImaging
import VoxeliaMedical
import VoxeliaSpatial
import VoxeliaStorage

@Suite("Source-bound original image pixel probing")
struct MedicalImageFrameProbeTests {
  @Test("stored and calibrated values use the same nearest pixel without requiring patient geometry")
  func nearestValues() throws {
    let source = try source()
    for (x, expected) in [(-0.5, 10), (0.49, 10), (0.5, 20), (1.49, 20)] {
      let plan = try MedicalImageFrameProbePlan(source: source, location: source.geometry.location(at: .init(x: x, y: 0)))
      let reading = try read(plan)
      #expect(reading.storedValue == Int64(expected))
      #expect(reading.calibratedValue == Double(expected * 2 + 10))
      #expect(reading.unit == .hounsfieldUnit)
      #expect(reading.planIdentity == plan.contentIdentity)
      #expect(plan.storedRequest.grid.pixelCount == 1 && plan.calibratedRequest.depth.sampleCount == 1)
      #expect(source.geometry.patientPlane == nil && source.geometry.pixelSpacing == nil)
    }
    #expect(throws: MedicalImageFrameRefusal.outsideImage) { try source.geometry.location(at: .init(x: 1.5, y: 0)) }
  }

  @Test("a foreign frame or changed geometry cannot reuse a location; different outputs cannot satisfy a plan")
  func exactBinding() throws {
    let source = try source()
    let location = try source.geometry.location(at: .zero)
    let foreign = try self.source(identityByte: 8)
    #expect(throws: MedicalImageFrameRefusal.sourceMismatch) { try MedicalImageFrameProbePlan(source: foreign, location: location) }
    let changed = try MedicalImageFrameSource(frame: source.frame, valuePipeline: source.valuePipeline,
      displayPixelAspectRatio: 1, pixelSpacing: .init(rowMillimetres: 2, columnMillimetres: 2, calibration: .sourceDeclared))
    #expect(throws: MedicalImageFrameRefusal.sourceMismatch) { try MedicalImageFrameProbePlan(source: changed, location: location) }
    let first = try MedicalImageFrameProbePlan(source: source, location: location)
    let second = try MedicalImageFrameProbePlan(source: source, location: source.geometry.location(at: .init(x: 1, y: 0)))
    #expect(first.contentIdentity != second.contentIdentity)
    #expect(throws: MedicalImageFrameProbeRefusal.resultMismatch) {
      try first.reading(stored: execute(first.storedRequest), calibrated: execute(second.calibratedRequest))
    }
  }

  @Test("HU requires both calibrated domain and unit; absence does not change the numeric value")
  func unitMeaning() throws {
    let source = try source()
    let foreignDomain = try ScalarValueDomainDescriptor(identity: .init(opaqueIdentity: identity(9)),
      unit: MedicalScalarValueIdentityLibrary.hounsfieldUnit, provenance: nil)
    for (domain, unit) in [(foreignDomain, MedicalImageFrameProbeUnit.unrecognized),
                          (source.valuePipeline.inputDomain, .unspecified)] {
      let changed = try MedicalImageFrameSource(frame: source.frame,
        valuePipeline: .init(inputDomain: source.valuePipeline.inputDomain, outputDomain: domain,
          transform: source.valuePipeline.transform), displayPixelAspectRatio: 3)
      let reading = try read(MedicalImageFrameProbePlan(source: changed, location: changed.geometry.location(at: .zero)))
      #expect(reading.unit == unit && reading.storedValue == 10 && reading.calibratedValue == 30)
    }
  }

  @Test("source padding and value-pipeline exclusions remain absent, never zero")
  func excludedValues() throws {
    let exclusion = try ScalarStoredValueExclusion(inclusiveLowerBound: 10, upperBound: 10)
    let padded = try source(exclusion: exclusion)
    let missing = try read(MedicalImageFrameProbePlan(source: padded, location: padded.geometry.location(at: .zero)))
    #expect(missing.storedValue == nil && missing.calibratedValue == nil)
    let source = try source()
    let pipelineExcluded = try MedicalImageFrameSource(frame: source.frame,
      valuePipeline: .init(inputDomain: source.valuePipeline.inputDomain, outputDomain: source.valuePipeline.outputDomain,
        transform: source.valuePipeline.transform, storedValueExclusion: exclusion), displayPixelAspectRatio: 1)
    let partial = try read(MedicalImageFrameProbePlan(source: pipelineExcluded,
      location: pipelineExcluded.geometry.location(at: .zero)))
    #expect(partial.storedValue == 10 && partial.calibratedValue == nil)
  }

  private func execute(_ request: ScalarGridSamplingRequest) throws -> ScalarGridSamplingResult {
    try ScalarGridSampling.execute(request, budget: .init(maximumOutputBytes: 128, maximumSampleCount: 1))
  }

  private func read(_ plan: MedicalImageFrameProbePlan) throws -> MedicalImageFrameProbeReading {
    try plan.reading(stored: execute(plan.storedRequest), calibrated: execute(plan.calibratedRequest))
  }

  private func identity(_ value: UInt8) throws -> VoxeliaOpaqueIdentity {
    VoxeliaOpaqueIdentity(domain: try VoxeliaDigestDomain("voxelia.validation.frame-probe.v1"), canonicalPayload: [value])
  }

  private func source(identityByte: UInt8 = 1, exclusion: ScalarStoredValueExclusion = .none) throws -> MedicalImageFrameSource {
    let bytes: [UInt8] = [10, 0, 20, 0, 30, 0, 40, 0]
    let dimensions = try VolumeDimensions(x: 2, y: 2, z: 1)
    let volume = try NativeScalarVolume(storage: ImmutableByteStorage(copying: bytes, budget: .init(maximumBytes: 8)),
      layout: .init(dimensions: dimensions, encoding: .unsignedInteger16, components: [.scalar]), byteOrder: .littleEndian,
      significantBits: .fullWidth(for: .unsignedInteger16), calibration: .init(slope: 1, intercept: 0), polarity: .lowValuesDark,
      geometry: .init(dimensions: dimensions, origin: .init(x: 7, y: 11, z: 13),
        xDirection: .init(x: 0, y: 1, z: 0), yDirection: .init(x: -1, y: 0, z: 0), zDirection: .init(x: 0, y: 0, z: 1),
        spacing: .init(x: 2, y: 3, z: 4)), sourceIdentity: identity(identityByte), storedValueExclusion: exclusion)
    let input = try ScalarValueDomainDescriptor(identity: .init(opaqueIdentity: identity(2)), unit: nil, provenance: nil)
    return try MedicalImageFrameSource(frame: ScalarImageFrame(identity: identity(identityByte),
      plane: NativeScalarPlane(field: ScalarImageField(sourceVolume: volume), zIndex: 0)),
      valuePipeline: .init(inputDomain: input, outputDomain: MedicalScalarValueIdentityLibrary.computedTomographyHounsfieldDescriptor(provenance: nil),
        transform: .affine(.init(scale: 2, offset: 10))), displayPixelAspectRatio: 5)
  }
}
