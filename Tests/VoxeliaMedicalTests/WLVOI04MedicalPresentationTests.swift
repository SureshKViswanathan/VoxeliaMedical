// SPDX-License-Identifier: MIT

import VoxeliaCore
import VoxeliaImaging
import VoxeliaRendering
import XCTest

@testable import VoxeliaMedical

final class WLVOI04MedicalPresentationTests: XCTestCase {
  func testCuratedCatalogPublishesVersionedLungSoftTissueBoneAndBrain() throws {
    let catalog = try MedicalPresentationPresetCatalog.computedTomography
    XCTAssertEqual(
      catalog.presets.map(\.identifier.rawValue),
      ["preset.ct.lung", "preset.ct.soft-tissue", "preset.ct.bone", "preset.ct.brain"]
    )
    XCTAssertEqual(
      catalog.presets.map(\.display.displayName),
      ["Lung", "Soft Tissue", "Bone", "Brain"]
    )
    XCTAssertEqual(
      catalog.presets.map(\.version.description),
      ["1.0.0", "1.0.0", "1.3.0", "1.0.0"]
    )
    XCTAssertEqual(Set(catalog.presets.map(\.contentIdentity.digest)).count, 4)
  }

  func testCuratedDisplayWindowsAndAnalyticalProfilesAreExact() throws {
    let expected: [(MedicalPresentationPreset, Double, Double)] = [
      (try MedicalPresentationPresetLibrary.computedTomographyLung(), -600, 1500),
      (try MedicalPresentationPresetLibrary.computedTomographySoftTissue(), 40, 400),
      (try MedicalPresentationPresetLibrary.computedTomographyBone(), 400, 1800),
      (try MedicalPresentationPresetLibrary.computedTomographyBrain(), 40, 80),
    ]
    for (preset, centre, width) in expected {
      guard case .window(let window) = preset.display.mapping else {
        return XCTFail("Curated CT display mapping must remain a window.")
      }
      XCTAssertEqual(window.centre, centre)
      XCTAssertEqual(window.width, width)
      XCTAssertEqual(window.function, .linearExact)
      XCTAssertTrue(try preset.display.validateMapping().isEmpty)
      XCTAssertEqual(try window.apply(to: centre - width / 2), 0, accuracy: 1e-12)
      XCTAssertEqual(try window.apply(to: centre), 0.5, accuracy: 1e-12)
      XCTAssertEqual(try window.apply(to: centre + width / 2), 1, accuracy: 1e-12)
    }
  }

  func testBrainIsAnExactDisplayPresetWithoutAnInferredVolumeMaterial() throws {
    let brain = try MedicalPresentationPresetLibrary.computedTomographyBrain()
    XCTAssertEqual(brain.identifier.rawValue, "preset.ct.brain")
    XCTAssertEqual(brain.display.displayName, "Brain")
    XCTAssertNil(brain.material)
    XCTAssertEqual(brain.display.provenance.attribution.author, "Raster Images India Private Ltd")
    XCTAssertEqual(brain.display.provenance.attribution.licenceIdentifier, "MIT")
    XCTAssertTrue(try brain.display.validateMapping().isEmpty)

    let resolution = try brain.resolve(in: compatibleContext())
    XCTAssertTrue(resolution.compatibility.isResolvable)
    XCTAssertNotNil(resolution.mapping)
    XCTAssertNil(resolution.mapping?.materialMapping)
  }

  func testOptionalMaterialsPreserveEveryLegacyControlPointAtDefaultWindow() throws {
    let pairs = [
      (
        try MedicalPresentationPresetLibrary.computedTomographyLung(),
        try MedicalPresetLibrary.computedTomographyLung()
      ),
      (
        try MedicalPresentationPresetLibrary.computedTomographySoftTissue(),
        try MedicalPresetLibrary.computedTomographySoftTissue()
      ),
      (
        try MedicalPresentationPresetLibrary.computedTomographyBone(),
        try MedicalPresetLibrary.computedTomographyBone()
      ),
    ]
    let context = try compatibleContext()
    for (presentation, legacy) in pairs {
      XCTAssertEqual(presentation.material?.transferFunction, legacy.transferFunction)
      XCTAssertTrue(try presentation.material?.validateIntent().isEmpty == true)
      let resolution = try presentation.resolve(in: context)
      XCTAssertEqual(
        try resolution.mapping?.resolvedMaterialTransferFunction(),
        legacy.transferFunction
      )
    }
  }

  func testCuratedMaterialsCarryMedicalOwnedHeadlightConfidence() throws {
    let expectations: [(MedicalPresentationPreset, Double, Int)] = [
      (try MedicalPresentationPresetLibrary.computedTomographyLung(), 200, 2),
      (try MedicalPresentationPresetLibrary.computedTomographySoftTissue(), 200, 2),
    ]
    for (preset, ramp, radius) in expectations {
      let material = try XCTUnwrap(preset.material)
      let shading = try XCTUnwrap(material.surfaceShading)
      XCTAssertEqual(shading.gradientConfidenceRamp, ramp)
      XCTAssertEqual(shading.gradientStencilRadius, radius)
      XCTAssertFalse(shading.rationale.isEmpty)
      let core = try material.coreMapping()
      XCTAssertEqual(
        core.headlightPolicy,
        try RenderHeadlightPolicy(gradientConfidenceRamp: ramp, gradientStencilRadius: radius)
      )
      let resolution = try preset.resolve(in: compatibleContext())
      XCTAssertEqual(resolution.mapping?.materialMapping?.headlightPolicy, core.headlightPolicy)
    }
    XCTAssertNil(try MedicalPresentationPresetLibrary.computedTomographyBrain().material)
    // Bone filters only its lighting field and retains the explicit preview stencil.
    let bone = try XCTUnwrap(MedicalPresentationPresetLibrary.computedTomographyBone().material)
    let policy = try XCTUnwrap(bone.surfaceShading)
    XCTAssertEqual(policy.gradientConfidenceRamp, 0)
    XCTAssertEqual(policy.gradientStencilRadius, 1)
    XCTAssertEqual(policy.previewGradientStencilRadius, 2)
    let core = try XCTUnwrap(bone.coreMapping().headlightPolicy)
    XCTAssertEqual(core.gradientStencilRadius, 1)
    XCTAssertEqual(core.previewGradientStencilRadius, 2)
    XCTAssertEqual(core.gradientFieldFilter, .binomialSevenTap)
    let guidance = try MedicalBoneWindowLevel(level: 500, width: 900).presentationMapping()
    XCTAssertEqual(guidance.materialMapping?.headlightPolicy, core)

  }

  func testSurfaceShadingIsIdentityBearingAndDelegatesNumericValidationToCore() throws {
    let softTissue = try MedicalPresentationPresetLibrary.computedTomographySoftTissue()
    let material = try XCTUnwrap(softTissue.material)
    let unshaded = try MedicalVolumeMaterialPreset(
      identifier: material.identifier,
      version: material.version,
      intendedMeaning: material.intendedMeaning,
      modalityProfile: material.modalityProfile,
      valueRequirement: material.valueRequirement,
      transferFunction: material.transferFunction,
      scalarBinding: material.scalarBinding,
      provenance: material.provenance,
      validationProfile: material.validationProfile
    )
    XCTAssertNil(unshaded.surfaceShading)
    XCTAssertNil(try unshaded.coreMapping().headlightPolicy)
    XCTAssertNotEqual(unshaded.contentIdentity, material.contentIdentity)
    XCTAssertEqual(unshaded.transferFunction, material.transferFunction)
    XCTAssertThrowsError(
      try MedicalSurfaceShadingPolicy(
        gradientConfidenceRamp: -1, gradientStencilRadius: 2, rationale: "negative"
      )
    ) { error in
      XCTAssertEqual(error as? RenderingContractError, .invalidHeadlightPolicy)
    }
    XCTAssertThrowsError(
      try MedicalSurfaceShadingPolicy(
        gradientConfidenceRamp: 200, gradientStencilRadius: 9, rationale: "radius"
      )
    )
    let first = try MedicalPresentationPresetLibrary.softTissueSurfaceShading()
    let second = try MedicalPresentationPresetLibrary.softTissueSurfaceShading()
    XCTAssertEqual(first.contentIdentity, second.contentIdentity)
    XCTAssertNotEqual(
      first.contentIdentity,
      try MedicalSurfaceShadingPolicy(
        gradientConfidenceRamp: 300,
        gradientStencilRadius: 1,
        rationale: "Synthetic comparison policy."
      ).contentIdentity
    )
  }

  func testCompatibilityReturnsAllFiveStatusesWithDeterministicReasons() throws {
    let bone = try MedicalPresentationPresetLibrary.computedTomographyBone()

    let compatible = try bone.compatibility(in: compatibleContext())
    XCTAssertEqual(compatible.status, .compatible)
    XCTAssertTrue(compatible.reasons.isEmpty)

    let constraint = try MedicalPresetApplicabilityConstraint(
      identifier: MedicalSemanticIdentifier("context.synthetic.confirmed"),
      reason: "The synthetic applicability condition must be confirmed by the host."
    )
    let constrainedDisplay = try MedicalDisplayPreset(
      identifier: bone.display.identifier,
      version: bone.display.version,
      displayName: bone.display.displayName,
      intendedMeaning: bone.display.intendedMeaning,
      modalityProfile: bone.display.modalityProfile,
      valueRequirement: bone.display.valueRequirement,
      mapping: bone.display.mapping,
      provenance: bone.display.provenance,
      validationProfile: bone.display.validationProfile,
      applicabilityConstraints: [constraint]
    )
    let constrained = try constrainedDisplay.compatibility(in: compatibleContext())
    XCTAssertEqual(constrained.status, .compatibleWithConstraints)
    XCTAssertEqual(constrained.reasons.map(\.code), [.applicabilityConstraintUnconfirmed])
    XCTAssertEqual(constrained.reasons.map(\.constraintIdentifier), [constraint.identifier])

    let unsupported = try bone.compatibility(
      in: MedicalDisplayContext(
        modality: .magneticResonance,
        valueDomain: otherValueDomain(),
        calibrationAvailability: .available(explicitCalibration())
      )
    )
    XCTAssertEqual(unsupported.status, .unsupportedValueDomain)
    XCTAssertEqual(
      unsupported.reasons.map(\.code),
      [.modalityMismatch, .valueDomainMismatch, .unitMismatch]
    )

    let insufficient = try bone.compatibility(
      in: MedicalDisplayContext(
        modality: nil,
        valueDomain: nil,
        calibrationAvailability: .unavailable
      )
    )
    XCTAssertEqual(insufficient.status, .insufficientMetadata)
    XCTAssertEqual(insufficient.reasons.map(\.code), [.modalityMissing, .valueDomainMissing])

    let unavailable = try bone.compatibility(
      in: MedicalDisplayContext(
        modality: .computedTomography,
        valueDomain: try valueDomain(),
        calibrationAvailability: .ambiguous
      )
    )
    XCTAssertEqual(unavailable.status, .unavailableCalibration)
    XCTAssertEqual(unavailable.reasons.map(\.code), [.calibrationAmbiguous])
  }

  func testConfirmedConstraintBecomesCompatible() throws {
    let bone = try MedicalPresentationPresetLibrary.computedTomographyBone()
    let constraint = try MedicalPresetApplicabilityConstraint(
      identifier: MedicalSemanticIdentifier("context.synthetic.confirmed"),
      reason: "Synthetic constraint."
    )
    let display = try MedicalDisplayPreset(
      identifier: bone.display.identifier,
      version: bone.display.version,
      displayName: bone.display.displayName,
      intendedMeaning: bone.display.intendedMeaning,
      modalityProfile: bone.display.modalityProfile,
      valueRequirement: bone.display.valueRequirement,
      mapping: bone.display.mapping,
      provenance: bone.display.provenance,
      validationProfile: bone.display.validationProfile,
      applicabilityConstraints: [constraint]
    )
    let context = MedicalDisplayContext(
      modality: .computedTomography,
      valueDomain: try valueDomain(),
      calibrationAvailability: .available(explicitCalibration()),
      confirmedApplicability: [constraint.identifier, constraint.identifier]
    )
    let result = try display.compatibility(in: context)
    XCTAssertEqual(result.status, .compatible)
    XCTAssertTrue(result.reasons.isEmpty)
    XCTAssertEqual(context.confirmedApplicability, [constraint.identifier])
  }

  func testResolutionProducesGenericCoreMappingOnlyWhenCompatible() throws {
    let bone = try MedicalPresentationPresetLibrary.computedTomographyBone()
    let accepted = try bone.resolve(in: compatibleContext())
    XCTAssertTrue(accepted.compatibility.isResolvable)
    XCTAssertNotNil(accepted.mapping)
    XCTAssertEqual(accepted.mapping?.origin.classification, .catalogueDefined)
    XCTAssertEqual(accepted.mapping?.fidelity, .exact)
    XCTAssertEqual(accepted.mapping?.window?.centre, 400)
    XCTAssertEqual(accepted.mapping?.window?.width, 1800)

    let refused = try bone.resolve(
      in: MedicalDisplayContext(
        modality: .computedTomography,
        valueDomain: try valueDomain(),
        calibrationAvailability: .unavailable
      )
    )
    XCTAssertEqual(refused.compatibility.status, .unavailableCalibration)
    XCTAssertNil(refused.mapping)
  }

  func testDomainAndUnitRequirementsIgnoreSourceSpecificProvenance() throws {
    let bone = try MedicalPresentationPresetLibrary.computedTomographyBone()
    let first = try bone.compatibility(
      in: MedicalDisplayContext(
        modality: .computedTomography,
        valueDomain: valueDomain(provenanceSeed: "source-a"),
        calibrationAvailability: .available(explicitCalibration())
      )
    )
    let second = try bone.compatibility(
      in: MedicalDisplayContext(
        modality: .computedTomography,
        valueDomain: valueDomain(provenanceSeed: "source-b"),
        calibrationAvailability: .available(explicitCalibration())
      )
    )
    XCTAssertEqual(first.status, .compatible)
    XCTAssertEqual(second.status, .compatible)
  }

  func testBoneGuidanceResolvesSeparateDisplayAndMaterialWithoutCoreClamping() throws {
    let adjusted = try MedicalBoneWindowLevel(level: 500, width: 900)
    let presentation = try adjusted.presentationMapping()
    XCTAssertEqual(presentation.window?.centre, 500)
    XCTAssertEqual(presentation.window?.width, 900)
    XCTAssertEqual(presentation.origin.classification, .userDefined)
    let material = try XCTUnwrap(presentation.resolvedMaterialTransferFunction())
    let original = try MedicalPresetLibrary.computedTomographyBone().transferFunction
    for (resolved, reference) in zip(material.controlPoints, original.controlPoints) {
      XCTAssertEqual(resolved.scalar, 500 + (reference.scalar - 400) * 0.5, accuracy: 1e-12)
      XCTAssertEqual(resolved.value, reference.value)
    }
  }

  func testContentIdentityIsDeterministicAndDefinitionSensitive() throws {
    let bone = try MedicalPresentationPresetLibrary.computedTomographyBone()
    let repeated = try MedicalPresentationPresetLibrary.computedTomographyBone()
    XCTAssertEqual(bone.contentIdentity, repeated.contentIdentity)
    XCTAssertEqual(bone.display.provenance, repeated.display.provenance)

    let renamed = try MedicalDisplayPreset(
      identifier: bone.display.identifier,
      version: bone.display.version,
      displayName: "Bone synthetic identity mutation",
      intendedMeaning: bone.display.intendedMeaning,
      modalityProfile: bone.display.modalityProfile,
      valueRequirement: bone.display.valueRequirement,
      mapping: bone.display.mapping,
      provenance: bone.display.provenance,
      validationProfile: bone.display.validationProfile
    )
    XCTAssertNotEqual(bone.display.contentIdentity, renamed.contentIdentity)
  }

  func testPresentationDefinitionRefusalsAreStableAndFailClosed() throws {
    XCTAssertEqual(MedicalPresentationRefusalRegistry.all.count, 6)
    XCTAssertEqual(Set(MedicalPresentationRefusalRegistry.all.map(\.code)).count, 6)
    XCTAssertEqual(
      MedicalPresentationRefusalRegistry.identity(for: .invalidDisplayProbe).code,
      "VOX-MEDP-003"
    )
    XCTAssertThrowsError(
      try MedicalDisplayProbe(
        label: "invalid",
        calibratedScalar: 0,
        expectedOutput: 2,
        tolerance: 0
      )
    )

    let bone = try MedicalPresentationPresetLibrary.computedTomographyBone()
    let duplicate = try MedicalPresetApplicabilityConstraint(
      identifier: MedicalSemanticIdentifier("context.synthetic.duplicate"),
      reason: "Synthetic duplicate constraint."
    )
    XCTAssertThrowsError(
      try MedicalDisplayPreset(
        identifier: bone.display.identifier,
        version: bone.display.version,
        displayName: bone.display.displayName,
        intendedMeaning: bone.display.intendedMeaning,
        modalityProfile: bone.display.modalityProfile,
        valueRequirement: bone.display.valueRequirement,
        mapping: bone.display.mapping,
        provenance: bone.display.provenance,
        validationProfile: bone.display.validationProfile,
        applicabilityConstraints: [duplicate, duplicate]
      )
    )
  }

  private func compatibleContext() throws -> MedicalDisplayContext {
    MedicalDisplayContext(
      modality: .computedTomography,
      valueDomain: try valueDomain(),
      calibrationAvailability: .available(explicitCalibration())
    )
  }

  private func explicitCalibration() -> MedicalCalibrationProvenance {
    MedicalCalibrationProvenance(slope: .explicit, intercept: .explicit)
  }

  private func valueDomain(
    provenanceSeed: String = "synthetic-source"
  ) throws -> ScalarValueDomainDescriptor {
    let provenance = try ScalarProvenanceIdentity(
      opaqueIdentity: VoxeliaOpaqueIdentity(
        domain: VoxeliaDigestDomain("voxelia.medical.tests.scalar-provenance.v1"),
        canonicalPayload: Array(provenanceSeed.utf8)
      )
    )
    return try MedicalScalarValueIdentityLibrary.computedTomographyHounsfieldDescriptor(
      provenance: provenance
    )
  }

  private func otherValueDomain() throws -> ScalarValueDomainDescriptor {
    try ScalarValueDomainDescriptor(
      identity: ScalarValueDomainIdentity(
        opaqueIdentity: VoxeliaOpaqueIdentity(
          domain: VoxeliaDigestDomain("voxelia.medical.tests.other-domain.v1"),
          canonicalPayload: [1]
        )
      ),
      unit: ScalarUnitIdentity(
        opaqueIdentity: VoxeliaOpaqueIdentity(
          domain: VoxeliaDigestDomain("voxelia.medical.tests.other-unit.v1"),
          canonicalPayload: [2]
        )
      ),
      provenance: nil
    )
  }

  // MARK: - Presentation field (D-99 successor)

  func testPresentationFieldPolicyTargetsOneMillimetreAndDerivesFactorsThroughCore() throws {
    let policy = try MedicalPresentationFieldPolicy.computedTomographyVolumeRendering()
    XCTAssertEqual(policy.targetVoxelSpacingMillimetres, 1.0)
    XCTAssertFalse(policy.rationale.isEmpty)
    let large = try VolumeDimensions(x: 512, y: 512, z: 2_580)
    let thin = try policy.reductionFactors(
      for: VoxelSpacing3D(x: 0.527, y: 0.527, z: 0.3), dimensions: large
    )
    XCTAssertEqual([thin.x, thin.y, thin.z], [2, 2, 3])
    let thick = try policy.reductionFactors(
      for: VoxelSpacing3D(x: 0.53, y: 0.53, z: 1.0), dimensions: large
    )
    XCTAssertEqual([thick.x, thick.y, thick.z], [2, 2, 1])
    let native = try policy.reductionFactors(
      for: VoxelSpacing3D(x: 0.8, y: 0.8, z: 1.5), dimensions: large
    )
    XCTAssertTrue(native.isIdentity)
    // A two-voxel synthetic extent is never reduced below Core's minimum.
    let tiny = try policy.reductionFactors(
      for: VoxelSpacing3D(x: 0.5, y: 0.5, z: 0.5), dimensions: VolumeDimensions(x: 2, y: 2, z: 2)
    )
    XCTAssertTrue(tiny.isIdentity)
    let again = try MedicalPresentationFieldPolicy.computedTomographyVolumeRendering()
    XCTAssertEqual(again.contentIdentity, policy.contentIdentity)
    let other = try MedicalPresentationFieldPolicy(
      targetVoxelSpacingMillimetres: 1.5, rationale: "test"
    )
    XCTAssertNotEqual(other.contentIdentity, policy.contentIdentity)
    XCTAssertThrowsError(
      try MedicalPresentationFieldPolicy(targetVoxelSpacingMillimetres: 0, rationale: "test")
    ) { error in
      XCTAssertTrue(error is ImagingContractError)
    }
    XCTAssertThrowsError(
      try MedicalPresentationFieldPolicy(targetVoxelSpacingMillimetres: 1, rationale: " ")
    )
  }

  // MARK: - Support exclusion (presentation-field successor)

  func testSupportExclusionPolicyAnchorsThePatientOnCorticalBoneThroughCore() throws {
    let policy = try MedicalPresentationSupportExclusionPolicy.computedTomographyVolumeRendering()
    XCTAssertEqual(policy.bodyThresholdHounsfield, -500)
    XCTAssertEqual(policy.corticalThresholdHounsfield, 700)
    XCTAssertEqual(policy.minimumCorticalVoxelCount, 1_000)
    XCTAssertEqual(policy.minimumBoundaryFaces, 2)
    XCTAssertEqual(policy.maximumExcludedFraction, 0.30)
    XCTAssertFalse(policy.rationale.isEmpty)
    let core = try policy.corePolicy()
    XCTAssertEqual(core.calibratedThreshold, -500)
    XCTAssertEqual(core.calibratedDenseThreshold, 700)
    XCTAssertEqual(core.minimumDenseVoxelCount, 1_000)
    XCTAssertEqual(core.minimumBoundaryFaces, 2)
    XCTAssertEqual(core.maximumExcludedFraction, 0.30)
    let again = try MedicalPresentationSupportExclusionPolicy.computedTomographyVolumeRendering()
    XCTAssertEqual(again.contentIdentity, policy.contentIdentity)
    let other = try MedicalPresentationSupportExclusionPolicy(
      bodyThresholdHounsfield: -500,
      corticalThresholdHounsfield: 700,
      minimumCorticalVoxelCount: 2_000,
      minimumBoundaryFaces: 2,
      maximumExcludedFraction: 0.30,
      rationale: policy.rationale
    )
    XCTAssertNotEqual(other.contentIdentity, policy.contentIdentity)
    // Numeric validation is Core's: a cortical threshold below the body
    // threshold, a zero count, seven faces or an empty rationale refuse.
    XCTAssertThrowsError(
      try MedicalPresentationSupportExclusionPolicy(
        bodyThresholdHounsfield: -500, corticalThresholdHounsfield: -600,
        minimumCorticalVoxelCount: 1_000, minimumBoundaryFaces: 2,
        maximumExcludedFraction: 0.30, rationale: policy.rationale
      )
    )
    XCTAssertThrowsError(
      try MedicalPresentationSupportExclusionPolicy(
        bodyThresholdHounsfield: -500, corticalThresholdHounsfield: 700,
        minimumCorticalVoxelCount: 0, minimumBoundaryFaces: 2,
        maximumExcludedFraction: 0.30, rationale: policy.rationale
      )
    )
    XCTAssertThrowsError(
      try MedicalPresentationSupportExclusionPolicy(
        bodyThresholdHounsfield: -500, corticalThresholdHounsfield: 700,
        minimumCorticalVoxelCount: 1_000, minimumBoundaryFaces: 7,
        maximumExcludedFraction: 0.30, rationale: policy.rationale
      )
    )
    XCTAssertThrowsError(
      try MedicalPresentationSupportExclusionPolicy(
        bodyThresholdHounsfield: -500, corticalThresholdHounsfield: 700,
        minimumCorticalVoxelCount: 1_000, minimumBoundaryFaces: 2,
        maximumExcludedFraction: 0.30, rationale: " "
      )
    )
  }
}
