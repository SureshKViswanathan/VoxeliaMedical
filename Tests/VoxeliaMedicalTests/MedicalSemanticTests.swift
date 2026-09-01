// SPDX-License-Identifier: MIT

import VoxeliaCore
import VoxeliaImaging
import VoxeliaRendering
import VoxeliaSpatial
import VoxeliaStorage
import XCTest

@testable import VoxeliaMedical

final class MedicalSemanticTests: XCTestCase {
  func testCoordinateConventionsAreExplicitAndPatientFree() throws {
    let lps = try MedicalCoordinateConvention.leftPosteriorSuperior
    let ras = try MedicalCoordinateConvention.rightAnteriorSuperior
    XCTAssertEqual(lps.positiveX, .left)
    XCTAssertEqual(lps.positiveY, .posterior)
    XCTAssertEqual(ras.positiveX, .right)
    XCTAssertEqual(ras.positiveY, .anterior)
    XCTAssertEqual(lps.positiveZ, .superior)
    XCTAssertEqual(ras.positiveZ, .superior)
  }

  func testCoordinateConventionRejectsRepeatedAnatomicalAxis() throws {
    XCTAssertThrowsError(
      try MedicalCoordinateConvention(
        identifier: MedicalSemanticIdentifier("coordinates.invalid"),
        positiveX: .left,
        positiveY: .right,
        positiveZ: .superior
      )
    )
  }

  func testPatientFrameInterpretationLabelsCardinalDirectionsWithoutCoreOwningMeaning() throws {
    let convention = try MedicalCoordinateConvention.leftPosteriorSuperior
    let interpretation = try MedicalOrientationAlgorithms.interpretPatientFrame(
      xDirection: UnitVector3D(x: 1, y: 0, z: 0),
      yDirection: UnitVector3D(x: 0, y: -1, z: 0),
      zDirection: UnitVector3D(x: 0, y: 0, z: -1),
      convention: convention)
    XCTAssertEqual(interpretation.xAxis.directions, [.left])
    XCTAssertEqual(interpretation.yAxis.directions, [.anterior])
    XCTAssertEqual(interpretation.zAxis.directions, [.inferior])
    XCTAssertEqual(interpretation.xAxis.description, "L")
  }

  func testObliqueDirectionProducesCompoundLabelRatherThanFalseCardinalLabel() throws {
    let direction = try UnitVector3D(
      x: Double(0.5).squareRoot(),
      y: -Double(0.5).squareRoot(),
      z: 0)
    let label = try MedicalOrientationAlgorithms.label(
      for: direction,
      convention: .leftPosteriorSuperior)
    XCTAssertEqual(label.directions, [.left, .anterior])
    XCTAssertEqual(label.description, "LA")
    XCTAssertTrue(label.isOblique)
  }

  func testReferenceFramesAreTotalForBothCoordinateConventions() throws {
    for convention in [
      try MedicalCoordinateConvention.leftPosteriorSuperior,
      try MedicalCoordinateConvention.rightAnteriorSuperior,
    ] {
      let frames = MedicalReferenceOrientation.allCases.map {
        MedicalOrientationAlgorithms.referenceFrame($0, convention: convention)
      }
      XCTAssertEqual(frames.map(\.orientation), MedicalReferenceOrientation.allCases)
      XCTAssertEqual(frames[0].normalPositive, convention.positiveZ)
      XCTAssertEqual(frames[1].normalPositive, convention.positiveY.opposite)
      XCTAssertEqual(frames[2].normalPositive, convention.positiveX)
    }
  }

  func testModalityProfilesSeparateQuantitativeFromRelativeMeaning() throws {
    XCTAssertTrue(try ModalitySemanticProfile.computedTomographyHounsfield.isQuantitative)
    XCTAssertFalse(try ModalitySemanticProfile.magneticResonanceRelativeSignal.isQuantitative)
    XCTAssertEqual(
      try ModalitySemanticProfile.petSUVBodyWeight.scalarMeaning,
      .standardizedUptakeBodyWeight
    )
  }

  func testDistanceCarriesUncertainty() throws {
    let start = try FinitePoint3D(x: 0, y: 0, z: 0)
    let end = try FinitePoint3D(x: 3, y: 4, z: 12)
    let measurement = try MedicalMeasurementAlgorithms.distance(
      from: start,
      to: end,
      coordinateStandardUncertainty: 0.5
    )
    XCTAssertEqual(measurement.value, 13, accuracy: 1e-12)
    XCTAssertEqual(
      measurement.standardUncertainty,
      0.5 * Double(2).squareRoot(),
      accuracy: 1e-12
    )
    XCTAssertEqual(measurement.unit, .millimeter)
  }

  func testMeasurementRefusesNonFiniteAndNegativeUncertainty() {
    XCTAssertThrowsError(
      try MedicalMeasurement(value: .nan, standardUncertainty: 0, unit: .unitless)
    )
    XCTAssertThrowsError(
      try MedicalMeasurement(value: 1, standardUncertainty: -0.1, unit: .unitless)
    )
  }

  func testRegistrationAssessmentUsesAllLandmarks() throws {
    let transform = try AffineTransform3D(rowMajor: [
      1, 0, 0, 10,
      0, 1, 0, -2,
      0, 0, 1, 3,
      0, 0, 0, 1,
    ])
    let moving = [
      try FinitePoint3D(x: 0, y: 0, z: 0),
      try FinitePoint3D(x: 5, y: 0, z: 0),
      try FinitePoint3D(x: 0, y: 7, z: 0),
    ]
    let offset = try FiniteVector3D(x: 10, y: -2, z: 3)
    let landmarks = try moving.map {
      MedicalLandmarkPair(moving: $0, fixed: try $0.adding(offset))
    }
    let specialisation = try MedicalRegistrationSpecialisation(
      identifier: MedicalSemanticIdentifier("registration.rigid.landmarks"),
      kind: .rigidLandmark,
      minimumLandmarkCount: 3,
      maximumRootMeanSquareResidualMM: 0.5,
      maximumIndividualResidualMM: 1
    )
    let assessment = try specialisation.assess(
      movingToFixed: transform,
      landmarks: landmarks
    )
    XCTAssertTrue(assessment.isWithinTolerance)
    XCTAssertEqual(assessment.rootMeanSquareResidual.value, 0, accuracy: 1e-12)
    XCTAssertEqual(assessment.maximumResidual.value, 0, accuracy: 1e-12)
  }

  func testRegistrationRefusesInsufficientLandmarks() throws {
    let specialisation = try MedicalRegistrationSpecialisation(
      identifier: MedicalSemanticIdentifier("registration.rigid.landmarks"),
      kind: .rigidLandmark,
      minimumLandmarkCount: 3,
      maximumRootMeanSquareResidualMM: 1,
      maximumIndividualResidualMM: 2
    )
    XCTAssertThrowsError(
      try specialisation.assess(
        movingToFixed: AffineTransform3D(rowMajor: [
          1, 0, 0, 0,
          0, 1, 0, 0,
          0, 0, 1, 0,
          0, 0, 0, 1,
        ]),
        landmarks: []
      )
    )
  }

  func testCTPresetCatalogIsAttributedAndIntentValid() throws {
    let catalog = try MedicalPresetCatalog.computedTomography
    XCTAssertEqual(catalog.presets.count, 3)
    for preset in catalog.presets {
      XCTAssertEqual(preset.attribution.author, "Raster Images India Private Ltd")
      XCTAssertEqual(preset.attribution.licenceIdentifier, "MIT")
      XCTAssertFalse(preset.attribution.referenceStep.isEmpty)
      XCTAssertEqual(preset.contentIdentity.schemaVersion, 1)
      XCTAssertTrue(try preset.validateIntent().isEmpty)
    }
    XCTAssertEqual(Set(catalog.presets.map(\.contentIdentity.digest)).count, 3)
  }

  func testPresetContentIdentityIsDeterministicAndContentSensitive() throws {
    let first = try MedicalPresetLibrary.computedTomographyBone()
    let repeated = try MedicalPresetLibrary.computedTomographyBone()
    XCTAssertEqual(first.contentIdentity, repeated.contentIdentity)

    let changed = try MedicalRenderingPreset(
      identifier: first.identifier,
      intendedMeaning: "Synthetic identity mutation of the intended meaning.",
      modalityProfile: first.modalityProfile,
      attribution: first.attribution,
      validationProfile: first.validationProfile,
      controlPoints: first.transferFunction.controlPoints
    )
    XCTAssertNotEqual(first.contentIdentity, changed.contentIdentity)
  }

  func testBoneWindowLevelDefaultPreservesValidatedBoneTransferFunction() throws {
    let window = try MedicalBoneWindowLevel.boneDefault
    let bone = try MedicalPresetLibrary.computedTomographyBone()
    XCTAssertEqual(window.level, 400)
    XCTAssertEqual(window.width, 1800)
    XCTAssertEqual(try window.transferFunction(), bone.transferFunction)
  }

  func testBoneWindowLevelShiftsAndScalesBoneControlPointsExactly() throws {
    let adjusted = try MedicalBoneWindowLevel.boneDefault.applying(
      deltaLevel: 100,
      deltaWidth: -900
    )
    let original = try MedicalPresetLibrary.computedTomographyBone()
    let transformed = try adjusted.transferFunction()
    XCTAssertEqual(adjusted.level, 500)
    XCTAssertEqual(adjusted.width, 900)
    XCTAssertEqual(transformed.controlPoints.count, original.transferFunction.controlPoints.count)
    for (output, input) in zip(
      transformed.controlPoints,
      original.transferFunction.controlPoints
    ) {
      XCTAssertEqual(output.scalar, 500 + (input.scalar - 400) * 0.5, accuracy: 1e-12)
      XCTAssertEqual(output.value, input.value)
    }
  }

  func testBoneWindowLevelRefusesInvalidAndOutOfRangeValues() throws {
    XCTAssertThrowsError(try MedicalBoneWindowLevel(level: .nan, width: 1800))
    XCTAssertThrowsError(try MedicalBoneWindowLevel(level: 400, width: 1))
    XCTAssertThrowsError(try MedicalBoneWindowLevel(level: 400, width: 4096))
    XCTAssertThrowsError(
      try MedicalBoneWindowLevel.boneDefault.applying(
        deltaLevel: .infinity,
        deltaWidth: 0
      )
    )
  }

  func testCTPresetCompatibilityRequiresModalityCoordinateAndExplicitCalibration() throws {
    let preset = try MedicalPresetLibrary.computedTomographySoftTissue()
    let requirement = preset.compatibilityRequirement(
      requiring: try .leftPosteriorSuperior
    )
    let compatible = MedicalRenderingInputSemantics(
      modality: .computedTomography,
      coordinateConvention: try .leftPosteriorSuperior,
      calibrationProvenance: MedicalCalibrationProvenance(
        slope: .explicit,
        intercept: .explicit
      )
    )
    let result = try requirement.validate(compatible)
    XCTAssertEqual(result.presetContentIdentity, preset.contentIdentity)
    XCTAssertEqual(result.coordinateConvention, try .leftPosteriorSuperior)
    XCTAssertTrue(result.explicitCalibrationValidated)

    let wrongModality = MedicalRenderingInputSemantics(
      modality: .magneticResonance,
      coordinateConvention: try .leftPosteriorSuperior,
      calibrationProvenance: compatible.calibrationProvenance
    )
    XCTAssertThrowsError(try requirement.validate(wrongModality)) { error in
      XCTAssertEqual(
        MedicalRefusalRegistry.identity(for: error)?.code,
        "VOX-MED-012"
      )
    }

    let wrongCoordinates = MedicalRenderingInputSemantics(
      modality: .computedTomography,
      coordinateConvention: try .rightAnteriorSuperior,
      calibrationProvenance: compatible.calibrationProvenance
    )
    XCTAssertThrowsError(try requirement.validate(wrongCoordinates)) { error in
      XCTAssertEqual(
        MedicalRefusalRegistry.identity(for: error)?.code,
        "VOX-MED-013"
      )
    }

    let defaultedCalibration = MedicalRenderingInputSemantics(
      modality: .computedTomography,
      coordinateConvention: try .leftPosteriorSuperior,
      calibrationProvenance: MedicalCalibrationProvenance(
        slope: .identityDefault,
        intercept: .explicit
      )
    )
    XCTAssertThrowsError(try requirement.validate(defaultedCalibration)) { error in
      XCTAssertEqual(
        MedicalRefusalRegistry.identity(for: error)?.code,
        "VOX-MED-014"
      )
    }
  }

  func testSoftTissuePresetSeesPastBone() throws {
    let preset = try MedicalPresetLibrary.computedTomographySoftTissue()
    XCTAssertGreaterThan(try preset.transferFunction.classify(40).opacity, 0.1)
    XCTAssertEqual(try preset.transferFunction.classify(700).opacity, 0, accuracy: 1e-12)
  }

  func testZeroOpacityAnchorsCarryNearestVisibleHue() throws {
    let preset = try MedicalPresetLibrary.computedTomographyBone()
    let invisible = try preset.transferFunction.classify(-1024)
    let visible = try preset.transferFunction.classify(700)
    XCTAssertEqual(invisible.red, visible.red, accuracy: 1e-12)
    XCTAssertGreaterThan(invisible.green, 0)
    XCTAssertGreaterThan(invisible.blue, 0)
  }

  func testCatalogRefusesDuplicateIdentifiers() throws {
    let preset = try MedicalPresetLibrary.computedTomographyBone()
    XCTAssertThrowsError(try MedicalPresetCatalog(presets: [preset, preset]))
  }

  func testIntentValidationFindsOpacityViolation() throws {
    let profile = MedicalValidationProfile(
      identifier: try MedicalSemanticIdentifier("validation.test.opacity"),
      modality: .computedTomography,
      probes: [
        try MedicalTissueProbe(
          label: "target",
          calibratedScalar: 0,
          minimumOpacity: 0.5,
          maximumOpacity: 1
        )
      ]
    )
    let preset = try MedicalRenderingPreset(
      identifier: MedicalSemanticIdentifier("preset.test.opacity"),
      intendedMeaning: "Synthetic refusal probe.",
      modalityProfile: .computedTomographyHounsfield,
      attribution: MedicalPresetAttribution(
        title: "Synthetic test",
        author: "Raster Images India Private Ltd",
        licenceIdentifier: "MIT",
        referenceStep: "Classify the synthetic scalar directly."
      ),
      validationProfile: profile,
      controlPoints: [
        RenderTransferControlPoint(
          scalar: -1,
          value: try RenderLinearRGBA(red: 1, green: 1, blue: 1, opacity: 0)
        ),
        RenderTransferControlPoint(
          scalar: 1,
          value: try RenderLinearRGBA(red: 1, green: 1, blue: 1, opacity: 0)
        ),
      ]
    )
    let findings = try preset.validateIntent()
    XCTAssertEqual(findings.map(\.code), ["VOX-MED-F001"])
    XCTAssertEqual(findings.map(\.severity), [.refusal])
  }

  func testVolumeSummaryUsesCalibratedValues() throws {
    let volume = try makeVolume(bytes: [0, 1, 2, 3], slope: 2, intercept: -1)
    let summary = try MedicalVolumeAlgorithms.summarize(volume)
    XCTAssertEqual(summary.sampleCount, 4)
    XCTAssertEqual(summary.minimum, -1)
    XCTAssertEqual(summary.maximum, 5)
    XCTAssertEqual(summary.mean, 2, accuracy: 1e-12)
    XCTAssertEqual(
      summary.populationStandardDeviation,
      Double(5).squareRoot(),
      accuracy: 1e-12
    )
  }

  func testRefusalRegistryIsUniqueAndComplete() {
    XCTAssertEqual(MedicalRefusalRegistry.all.count, 15)
    XCTAssertEqual(Set(MedicalRefusalRegistry.all.map(\.code)).count, 15)
    XCTAssertEqual(
      MedicalRefusalRegistry.identity(for: MedicalContractError.negativeUncertainty)?.code,
      "VOX-MED-003"
    )
  }

  private func makeVolume(
    bytes: [UInt8],
    slope: Double,
    intercept: Double
  ) throws -> NativeScalarVolume {
    let dimensions = try VolumeDimensions(x: bytes.count, y: 1, z: 1)
    let layout = try ContiguousVolumeLayout(
      dimensions: dimensions,
      encoding: .unsignedInteger8,
      components: [.scalar]
    )
    let origin = try FinitePoint3D(x: 0, y: 0, z: 0)
    let xDirection = try UnitVector3D(x: 1, y: 0, z: 0)
    let yDirection = try UnitVector3D(x: 0, y: 1, z: 0)
    let zDirection = try UnitVector3D(x: 0, y: 0, z: 1)
    return try NativeScalarVolume(
      storage: ImmutableByteStorage(
        copying: bytes,
        budget: ByteStorageBudget(maximumBytes: bytes.count)
      ),
      layout: layout,
      byteOrder: .littleEndian,
      significantBits: .fullWidth(for: .unsignedInteger8),
      calibration: LinearCalibration(slope: slope, intercept: intercept),
      polarity: .lowValuesDark,
      geometry: VoxelCenterGeometry(
        dimensions: dimensions,
        origin: origin,
        xDirection: xDirection,
        yDirection: yDirection,
        zDirection: zDirection,
        spacing: VoxelSpacing3D(x: 1, y: 1, z: 1),
        requiring: .rightHanded
      ),
      sourceIdentity: VoxeliaOpaqueIdentity(
        domain: try VoxeliaDigestDomain("voxelia.medical.tests.volume-source.v1"),
        canonicalPayload: bytes
      )
    )
  }
}
