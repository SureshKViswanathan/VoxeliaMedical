// SPDX-License-Identifier: MIT

import Testing
import VoxeliaCore
import VoxeliaImaging
import VoxeliaMedical
import VoxeliaSpatial
import VoxeliaStorage

@Suite("Medical full-depth reference projections")
struct MedicalFullDepthProjectionTests {
  @Test("even-depth centre is between slices and all reducers use calibrated originals")
  func completeDepth() throws {
    let original = try source()
    let stack = try stack(original)
    for (mode, values) in [
      (MedicalReformatMode.maximumIntensity, [190.0, 210]),
      (.minimumIntensity, [-10.0, 10]), (.averageIntensity, [90.0, 110]),
    ] {
      let projection = try MedicalFullDepthProjection(
        stack: stack, mode: mode,
        maximumSampleSpacingMM: 6, maximumSamples: 2)
      #expect(projection.prescription.grid.frame.origin.z == 13)
      #expect(projection.slab.thicknessMM == 6 && projection.slab.depth.sampleCount == 2)
      let plan = try projection.plan(source: original, interpolation: .nearest)
      let result = try ScalarGridSampling.execute(
        plan.request,
        budget: .init(maximumOutputBytes: 1024, maximumSampleCount: 4))
      #expect(result.samples.map { $0?.value } == values.map(Optional.some))
      #expect(plan.request.field.fieldIdentity == original.field.fieldIdentity)
      #expect(projection.sourceFieldIdentity == original.field.fieldIdentity)
      #expect(projection.referenceStackIdentity == stack.contentIdentity)
      #expect(
        projection
          == (try MedicalFullDepthProjection(
            stack: stack, mode: mode,
            maximumSampleSpacingMM: 6, maximumSamples: 2)))
    }
  }

  @Test("source substitution and insufficient depth budget refuse")
  func refusals() throws {
    let original = try source()
    let stack = try stack(original)
    #expect(throws: MedicalFullDepthProjectionRefusal.projectionModeRequired) {
      try MedicalFullDepthProjection(
        stack: stack, mode: .slice, maximumSampleSpacingMM: 6, maximumSamples: 2)
    }
    #expect(throws: MedicalReformatRefusal.depthSampleLimitExceeded) {
      try MedicalFullDepthProjection(
        stack: stack, mode: .maximumIntensity,
        maximumSampleSpacingMM: 1, maximumSamples: 2)
    }
    let projection = try MedicalFullDepthProjection(
      stack: stack, mode: .maximumIntensity,
      maximumSampleSpacingMM: 6, maximumSamples: 2)
    #expect(throws: MedicalFullDepthProjectionRefusal.sourceMismatch) {
      try projection.plan(source: source(identityByte: 2), interpolation: .nearest)
    }
    let differentLimit = try MedicalFullDepthProjection(
      stack: stack, mode: .maximumIntensity,
      maximumSampleSpacingMM: 6, maximumSamples: 3)
    #expect(projection.contentIdentity != differentLimit.contentIdentity)
    #expect(projection.slab == differentLimit.slab)
  }

  private func stack(_ source: MedicalReformatSource) throws -> MedicalReferencePlaneStack {
    try .init(
      source: source, orientation: .axial,
      sampling: .init(
        maximumInPlaneSpacingMM: 1,
        maximumThroughPlaneSpacingMM: 6, maximumColumns: 2, maximumRows: 1, maximumPlanes: 2))
  }

  private func source(identityByte: UInt8 = 1) throws -> MedicalReformatSource {
    let identity = VoxeliaOpaqueIdentity(
      domain: try .init("voxelia.validation.full-depth.v1"),
      canonicalPayload: [identityByte])
    let dimensions = try VolumeDimensions(x: 2, y: 1, z: 2)
    let calibration = try LinearCalibration(slope: 2, intercept: -10)
    let volume = try NativeScalarVolume(
      storage: ImmutableByteStorage(
        copying: [0, 0, 10, 0, 100, 0, 110, 0],
        budget: .init(maximumBytes: 8)),
      layout: .init(
        dimensions: dimensions,
        encoding: .unsignedInteger16, components: [.scalar]), byteOrder: .littleEndian,
      significantBits: .fullWidth(for: .unsignedInteger16), calibration: calibration,
      polarity: .lowValuesDark,
      geometry: .init(
        dimensions: dimensions, origin: .init(x: 0, y: 0, z: 10),
        xDirection: .init(x: 1, y: 0, z: 0), yDirection: .init(x: 0, y: 1, z: 0),
        zDirection: .init(x: 0, y: 0, z: 1), spacing: .init(x: 1, y: 1, z: 6)),
      sourceIdentity: identity)
    let domain = try ScalarValueDomainDescriptor(
      identity: .init(opaqueIdentity: identity), unit: nil, provenance: nil)
    let pipeline = try ScalarValuePipeline(
      inputDomain: domain,
      outputDomain: MedicalScalarValueIdentityLibrary.computedTomographyHounsfieldDescriptor(
        provenance: nil),
      transform: .affine(.init(calibration)))
    return try MedicalReformatSource(
      field: .init(sourceVolume: volume), coordinateSpaceIdentity: identity,
      convention: .leftPosteriorSuperior, valuePipeline: pipeline)
  }
}
