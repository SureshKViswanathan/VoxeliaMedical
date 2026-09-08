// SPDX-License-Identifier: MIT

import VoxeliaRendering
import XCTest

@testable import VoxeliaMedical

/// Bone material revision 1.1.0: the opacity onset sits at +200 HU so that the
/// positive noise tail of dense soft tissue no longer accumulates into a veil,
/// while the mineralised-tissue knots from +250 HU upward are untouched.
final class MedicalBoneOpacityOnsetTests: XCTestCase {
  func testBoneMaterialIsFullyTransparentBelowTwoHundredHounsfield() throws {
    let material = try MedicalPresetLibrary.computedTomographyBone().transferFunction
    for hounsfield in [-1024.0, -500, 0, 40, 120, 150, 199, 200] {
      XCTAssertEqual(
        try material.classify(hounsfield).opacity, 0, accuracy: 0,
        "opacity leaks below the onset at \(hounsfield) HU"
      )
    }
    XCTAssertGreaterThan(try material.classify(201).opacity, 0)
  }

  func testBoneMaterialKnotsFromTwoHundredFiftyHounsfieldUpwardAreUnchanged() throws {
    let material = try MedicalPresetLibrary.computedTomographyBone().transferFunction
    let expected: [(Double, Double)] = [(250, 0.04), (450, 0.25), (700, 0.60), (1500, 0.92)]
    for (hounsfield, opacity) in expected {
      XCTAssertEqual(try material.classify(hounsfield).opacity, opacity, accuracy: 1e-12)
    }
    XCTAssertEqual(material.controlPoints.count, 6)
    XCTAssertEqual(material.controlPoints[1].scalar, 200)
    XCTAssertEqual(material.controlPoints[0].value, material.controlPoints[1].value)
  }

  func testBoneIntentProfileValidatesTheOnsetAndStaysSatisfied() throws {
    let preset = try MedicalPresetLibrary.computedTomographyBone()
    let probes = preset.validationProfile.probes
    XCTAssertEqual(
      probes.map(\.label),
      ["aerated lung", "soft tissue", "enhanced parenchyma", "cortical bone"]
    )
    let parenchyma = try XCTUnwrap(probes.first { $0.label == "enhanced parenchyma" })
    XCTAssertEqual(parenchyma.calibratedScalar, 150)
    XCTAssertEqual(parenchyma.maximumOpacity, 0)
    XCTAssertTrue(try preset.validateIntent().isEmpty)
  }

  func testBonePresentationPresetRevisionOneThreePreservesMaterialAndWindow() throws {
    let bone = try MedicalPresentationPresetLibrary.computedTomographyBone()
    XCTAssertEqual(bone.version.description, "1.3.0")
    XCTAssertEqual(bone.display.version.description, "1.3.0")
    XCTAssertEqual(bone.display.provenance.sourceVersion.description, "1.3.0")
    let material = try XCTUnwrap(bone.material)
    XCTAssertEqual(material.version.description, "1.3.0")
    let shading = try XCTUnwrap(material.surfaceShading)
    XCTAssertEqual(shading.gradientConfidenceRamp, 0)
    XCTAssertEqual(shading.gradientStencilRadius, 1)
    XCTAssertEqual(shading.previewGradientStencilRadius, 2)
    XCTAssertEqual(shading.gradientFieldFilter, .binomialSevenTap)
    XCTAssertEqual(try shading.coreHeadlightPolicy().gradientFieldFilter, .binomialSevenTap)
    XCTAssertEqual(bone.display.mapping, .window(try WindowMapping(centre: 400, width: 1800, function: .linearExact)))
    for other in [
      try MedicalPresentationPresetLibrary.computedTomographyLung(),
      try MedicalPresentationPresetLibrary.computedTomographySoftTissue(),
      try MedicalPresentationPresetLibrary.computedTomographyBrain(),
    ] {
      XCTAssertEqual(other.version.description, "1.0.0")
    }
  }

  func testRevisionIsPartOfTheContentIdentity() throws {
    let bone = try MedicalPresentationPresetLibrary.computedTomographyBone()
    let material = try XCTUnwrap(bone.material)
    let asVersionOne = try MedicalVolumeMaterialPreset(
      identifier: material.identifier,
      version: MedicalPresetVersion.version1,
      intendedMeaning: material.intendedMeaning,
      modalityProfile: material.modalityProfile,
      valueRequirement: material.valueRequirement,
      transferFunction: material.transferFunction,
      scalarBinding: material.scalarBinding,
      provenance: material.provenance,
      validationProfile: material.validationProfile,
      surfaceShading: material.surfaceShading
    )
    XCTAssertNotEqual(asVersionOne.contentIdentity, material.contentIdentity)
    XCTAssertNotEqual(asVersionOne.contentIdentity, bone.contentIdentity)
  }

  func testBoneGuidanceCarriesTheRevisedOnsetThroughTheDefaultWindow() throws {
    let resolved = try MedicalBoneWindowLevel.boneDefault.transferFunction()
    XCTAssertEqual(try resolved.classify(150).opacity, 0, accuracy: 0)
    XCTAssertEqual(try resolved.classify(700).opacity, 0.60, accuracy: 1e-12)
  }
  func testFilteredLightingIsBoundAcrossWindowsAndOtherPresetsStayUnfiltered() throws {
    let unfiltered = try MedicalSurfaceShadingPolicy(
      gradientConfidenceRamp: 0, gradientStencilRadius: 1, rationale: "Independent policy witness")
    let filtered = try MedicalSurfaceShadingPolicy(
      gradientConfidenceRamp: 0, gradientStencilRadius: 1, rationale: "Independent policy witness",
      gradientFieldFilter: .binomialSevenTap)
    XCTAssertNotEqual(unfiltered.contentIdentity, filtered.contentIdentity)
    for (level, width) in [(400.0, 1800.0), (533, 1807), (100, 500)] {
      let mapping = try MedicalBoneWindowLevel(level: level, width: width).presentationMapping()
      XCTAssertEqual(mapping.materialMapping?.headlightPolicy?.gradientFieldFilter, .binomialSevenTap)
    }
    for preset in [try MedicalPresentationPresetLibrary.computedTomographyLung(),
      try MedicalPresentationPresetLibrary.computedTomographySoftTissue()] {
      let material = try XCTUnwrap(preset.material)
      XCTAssertEqual(try material.coreMapping().headlightPolicy?.gradientFieldFilter, RenderGradientFieldFilter.none)
    }
  }

  func testPreviewStencilIsIdentityBearingAndUsesCoreBounds() throws {
    let primary = try MedicalSurfaceShadingPolicy(
      gradientConfidenceRamp: 0, gradientStencilRadius: 1, rationale: "Synthetic identity witness")
    let preview = try MedicalSurfaceShadingPolicy(
      gradientConfidenceRamp: 0, gradientStencilRadius: 1, rationale: "Synthetic identity witness",
      previewGradientStencilRadius: 2)
    XCTAssertNotEqual(primary.contentIdentity, preview.contentIdentity)
    XCTAssertEqual(primary.gradientStencilRadius, preview.gradientStencilRadius)
    XCTAssertEqual(try preview.coreHeadlightPolicy().previewGradientStencilRadius, 2)
    for radius in [0, 5] {
      XCTAssertThrowsError(try MedicalSurfaceShadingPolicy(
        gradientConfidenceRamp: 0, gradientStencilRadius: 1, rationale: "Invalid preview witness",
        previewGradientStencilRadius: radius))
    }
  }

}
