// SPDX-License-Identifier: MIT

import VoxeliaCore

/// Versioned, deterministic identity of every semantic and rendering field in
/// a medical preset.
public struct MedicalPresetContentIdentity: Hashable, Sendable, CustomStringConvertible {
  public static let currentSchemaVersion: UInt32 = 1

  public let schemaVersion: UInt32
  public let digest: VoxeliaDigest

  public var description: String {
    "medical-preset-v\(schemaVersion):\(digest.hex)"
  }

  init(
    identifier: MedicalSemanticIdentifier,
    intendedMeaning: String,
    modalityProfile: ModalitySemanticProfile,
    attribution: MedicalPresetAttribution,
    validationProfile: MedicalValidationProfile,
    transferFunctionIdentity: VoxeliaDigest
  ) throws {
    schemaVersion = Self.currentSchemaVersion
    var encoder = CanonicalDigestEncoder(
      domain: try VoxeliaDigestDomain("voxelia.medical.rendering-preset.v1")
    )
    encoder.append(schemaVersion)
    encoder.append(identifier.rawValue)
    encoder.append(intendedMeaning)
    encoder.append(modalityProfile.identifier.rawValue)
    encoder.append(modalityProfile.modality.rawValue)
    encoder.append(modalityProfile.scalarMeaning.rawValue)
    encoder.append(modalityProfile.isQuantitative)
    encoder.append(modalityProfile.requiresExplicitCalibration)
    encoder.append(attribution.title)
    encoder.append(attribution.author)
    encoder.append(attribution.licenceIdentifier)
    encoder.append(attribution.referenceStep)
    encoder.append(validationProfile.identifier.rawValue)
    encoder.append(validationProfile.modality.rawValue)
    encoder.append(UInt64(validationProfile.probes.count))
    for probe in validationProfile.probes {
      encoder.append(probe.label)
      try encoder.append(probe.calibratedScalar)
      try encoder.append(probe.minimumOpacity)
      try encoder.append(probe.maximumOpacity)
    }
    encoder.append(transferFunctionIdentity)
    digest = encoder.finalize()
  }
}

/// Application-neutral provenance of one value in a linear calibration.
///
/// The producer decides how a value became explicit. Medical does not inspect
/// DICOM attributes, source files, application state or renderer state.
public enum MedicalCalibrationValueProvenance: String, CaseIterable, Hashable, Sendable {
  case explicit
  case identityDefault
}

public struct MedicalCalibrationProvenance: Hashable, Sendable {
  public let slope: MedicalCalibrationValueProvenance
  public let intercept: MedicalCalibrationValueProvenance

  public init(
    slope: MedicalCalibrationValueProvenance,
    intercept: MedicalCalibrationValueProvenance
  ) {
    self.slope = slope
    self.intercept = intercept
  }

  public var isFullyExplicit: Bool {
    slope == .explicit && intercept == .explicit
  }
}

/// Medical meaning supplied by an external composition host after its own
/// source-specific admission and interpretation have completed.
public struct MedicalRenderingInputSemantics: Hashable, Sendable {
  public let modality: MedicalModality
  public let coordinateConvention: MedicalCoordinateConvention
  public let calibrationProvenance: MedicalCalibrationProvenance

  public init(
    modality: MedicalModality,
    coordinateConvention: MedicalCoordinateConvention,
    calibrationProvenance: MedicalCalibrationProvenance
  ) {
    self.modality = modality
    self.coordinateConvention = coordinateConvention
    self.calibrationProvenance = calibrationProvenance
  }
}

/// Preset-owned medical requirements with an explicit host-selected coordinate
/// convention. The host cannot omit coordinate binding when validating input.
public struct MedicalPresetCompatibilityRequirement: Hashable, Sendable {
  public let presetIdentifier: MedicalSemanticIdentifier
  public let presetContentIdentity: MedicalPresetContentIdentity
  public let modality: MedicalModality
  public let coordinateConvention: MedicalCoordinateConvention
  public let requiresExplicitCalibration: Bool

  public func validate(_ input: MedicalRenderingInputSemantics) throws
    -> MedicalPresetCompatibility
  {
    guard input.modality == modality else {
      throw MedicalContractError.incompatibleInputModality(
        expected: modality,
        observed: input.modality
      )
    }
    guard input.coordinateConvention == coordinateConvention else {
      throw MedicalContractError.incompatibleCoordinateConvention(
        expected: coordinateConvention.identifier.rawValue,
        observed: input.coordinateConvention.identifier.rawValue
      )
    }
    guard !requiresExplicitCalibration || input.calibrationProvenance.isFullyExplicit else {
      throw MedicalContractError.explicitCalibrationRequired
    }
    return MedicalPresetCompatibility(
      presetIdentifier: presetIdentifier,
      presetContentIdentity: presetContentIdentity,
      modality: modality,
      coordinateConvention: coordinateConvention,
      explicitCalibrationValidated: requiresExplicitCalibration
    )
  }
}

/// Immutable proof that the supplied meaning satisfied one exact preset and
/// coordinate contract.
public struct MedicalPresetCompatibility: Hashable, Sendable {
  public let presetIdentifier: MedicalSemanticIdentifier
  public let presetContentIdentity: MedicalPresetContentIdentity
  public let modality: MedicalModality
  public let coordinateConvention: MedicalCoordinateConvention
  public let explicitCalibrationValidated: Bool

}

extension MedicalRenderingPreset {
  /// Binds this exact preset to an explicit patient-coordinate convention.
  public func compatibilityRequirement(
    requiring coordinateConvention: MedicalCoordinateConvention
  ) -> MedicalPresetCompatibilityRequirement {
    MedicalPresetCompatibilityRequirement(
      presetIdentifier: identifier,
      presetContentIdentity: contentIdentity,
      modality: modalityProfile.modality,
      coordinateConvention: coordinateConvention,
      requiresExplicitCalibration: modalityProfile.requiresExplicitCalibration
    )
  }
}
