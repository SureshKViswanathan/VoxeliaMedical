// SPDX-License-Identifier: MIT

import VoxeliaCore

/// Canonical scalar-domain identities used for cross-repository composition.
/// The published seed strings are stable vocabulary; producers can reproduce
/// the same opaque Core identities without depending on VoxeliaMedical.
public enum MedicalScalarValueIdentityLibrary {
  public static let computedTomographyHounsfieldDomainSeed =
    "voxelia.standard.scalar-domain.ct-hounsfield.v1"
  public static let hounsfieldUnitSeed = "voxelia.standard.scalar-unit.ucum-hounsfield.v1"

  public static var computedTomographyHounsfieldDomain: ScalarValueDomainIdentity {
    get throws {
      try ScalarValueDomainIdentity(
        opaqueIdentity: VoxeliaOpaqueIdentity(
          domain: VoxeliaDigestDomain("voxelia.scalar-domain.standard.v1"),
          canonicalPayload: Array(computedTomographyHounsfieldDomainSeed.utf8)
        )
      )
    }
  }

  public static var hounsfieldUnit: ScalarUnitIdentity {
    get throws {
      try ScalarUnitIdentity(
        opaqueIdentity: VoxeliaOpaqueIdentity(
          domain: VoxeliaDigestDomain("voxelia.scalar-unit.standard.v1"),
          canonicalPayload: Array(hounsfieldUnitSeed.utf8)
        )
      )
    }
  }

  public static func computedTomographyHounsfieldDescriptor(
    provenance: ScalarProvenanceIdentity?
  ) throws -> ScalarValueDomainDescriptor {
    try ScalarValueDomainDescriptor(
      identity: computedTomographyHounsfieldDomain,
      unit: hounsfieldUnit,
      provenance: provenance
    )
  }
}

public struct MedicalPresetValueRequirement: Hashable, Sendable {
  public let modality: MedicalModality
  public let domainIdentity: ScalarValueDomainIdentity
  public let unitIdentity: ScalarUnitIdentity?
  public let requiresExplicitCalibration: Bool

  public init(
    modality: MedicalModality,
    domainIdentity: ScalarValueDomainIdentity,
    unitIdentity: ScalarUnitIdentity?,
    requiresExplicitCalibration: Bool
  ) {
    self.modality = modality
    self.domainIdentity = domainIdentity
    self.unitIdentity = unitIdentity
    self.requiresExplicitCalibration = requiresExplicitCalibration
  }

  public static var computedTomographyHounsfield: Self {
    get throws {
      Self(
        modality: .computedTomography,
        domainIdentity: try MedicalScalarValueIdentityLibrary
          .computedTomographyHounsfieldDomain,
        unitIdentity: try MedicalScalarValueIdentityLibrary.hounsfieldUnit,
        requiresExplicitCalibration: true
      )
    }
  }
}

public enum MedicalCalibrationAvailability: Hashable, Sendable {
  case available(MedicalCalibrationProvenance)
  case unavailable
  case ambiguous
}

/// Already-interpreted, source-neutral context supplied by a composition host.
/// It deliberately contains no source attributes or active-selection state.
/// Source-specific provenance is retained in the descriptor but excluded from
/// domain and unit compatibility equality.
public struct MedicalDisplayContext: Hashable, Sendable {
  public let modality: MedicalModality?
  public let valueDomain: ScalarValueDomainDescriptor?
  public let calibrationAvailability: MedicalCalibrationAvailability
  public let confirmedApplicability: [MedicalSemanticIdentifier]

  public init(
    modality: MedicalModality?,
    valueDomain: ScalarValueDomainDescriptor?,
    calibrationAvailability: MedicalCalibrationAvailability,
    confirmedApplicability: [MedicalSemanticIdentifier] = []
  ) {
    self.modality = modality
    self.valueDomain = valueDomain
    self.calibrationAvailability = calibrationAvailability
    self.confirmedApplicability = Array(Set(confirmedApplicability)).sorted {
      $0.rawValue < $1.rawValue
    }
  }
}

public struct MedicalPresetApplicabilityConstraint: Hashable, Sendable {
  public let identifier: MedicalSemanticIdentifier
  public let reason: String

  public init(identifier: MedicalSemanticIdentifier, reason: String) throws {
    self.identifier = identifier
    self.reason = try validateMedicalPresentationText(reason, field: .constraintReason)
  }
}

public enum MedicalPresetCompatibilityStatus: String, CaseIterable, Hashable, Sendable {
  case compatible
  case compatibleWithConstraints
  case unsupportedValueDomain
  case insufficientMetadata
  case unavailableCalibration
}

public enum MedicalPresetCompatibilityReasonCode: String, CaseIterable, Hashable, Sendable {
  case modalityMissing
  case valueDomainMissing
  case unitMissing
  case modalityMismatch
  case valueDomainMismatch
  case unitMismatch
  case calibrationUnavailable
  case calibrationAmbiguous
  case calibrationNotExplicit
  case applicabilityConstraintUnconfirmed
}

public struct MedicalPresetCompatibilityReason: Hashable, Sendable {
  public let code: MedicalPresetCompatibilityReasonCode
  public let summary: String
  public let constraintIdentifier: MedicalSemanticIdentifier?

  init(
    code: MedicalPresetCompatibilityReasonCode,
    summary: String,
    constraintIdentifier: MedicalSemanticIdentifier? = nil
  ) throws {
    self.code = code
    self.summary = try validateMedicalPresentationText(summary, field: .compatibilityReason)
    self.constraintIdentifier = constraintIdentifier
  }
}

public struct MedicalPresetCompatibilityResult: Hashable, Sendable {
  public let presetIdentifier: MedicalSemanticIdentifier
  public let presetVersion: MedicalPresetVersion
  public let presetContentIdentity: MedicalPresentationContentIdentity
  public let status: MedicalPresetCompatibilityStatus
  public let reasons: [MedicalPresetCompatibilityReason]

  init(
    presetIdentifier: MedicalSemanticIdentifier,
    presetVersion: MedicalPresetVersion,
    presetContentIdentity: MedicalPresentationContentIdentity,
    status: MedicalPresetCompatibilityStatus,
    reasons: [MedicalPresetCompatibilityReason]
  ) {
    self.presetIdentifier = presetIdentifier
    self.presetVersion = presetVersion
    self.presetContentIdentity = presetContentIdentity
    self.status = status
    self.reasons = reasons
  }

  public var isResolvable: Bool {
    status == .compatible || status == .compatibleWithConstraints
  }
}

extension MedicalPresetValueRequirement {
  func compatibility(
    presetIdentifier: MedicalSemanticIdentifier,
    presetVersion: MedicalPresetVersion,
    presetContentIdentity: MedicalPresentationContentIdentity,
    constraints: [MedicalPresetApplicabilityConstraint],
    context: MedicalDisplayContext
  ) throws -> MedicalPresetCompatibilityResult {
    var reasons: [MedicalPresetCompatibilityReason] = []

    if context.modality == nil {
      reasons.append(
        try MedicalPresetCompatibilityReason(
          code: .modalityMissing,
          summary: "Modality semantics were not supplied."
        )
      )
    }
    if context.valueDomain == nil {
      reasons.append(
        try MedicalPresetCompatibilityReason(
          code: .valueDomainMissing,
          summary: "Calibrated scalar-domain semantics were not supplied."
        )
      )
    } else if unitIdentity != nil, context.valueDomain?.unit == nil {
      reasons.append(
        try MedicalPresetCompatibilityReason(
          code: .unitMissing,
          summary: "The required calibrated scalar unit was not supplied."
        )
      )
    }
    if !reasons.isEmpty {
      return result(
        presetIdentifier,
        presetVersion,
        presetContentIdentity,
        .insufficientMetadata,
        reasons
      )
    }

    if context.modality != modality {
      reasons.append(
        try MedicalPresetCompatibilityReason(
          code: .modalityMismatch,
          summary: "The supplied modality does not use this preset's calibrated value domain."
        )
      )
    }
    if context.valueDomain?.identity != domainIdentity {
      reasons.append(
        try MedicalPresetCompatibilityReason(
          code: .valueDomainMismatch,
          summary: "The supplied calibrated scalar-domain identity is unsupported."
        )
      )
    }
    if let unitIdentity, context.valueDomain?.unit != unitIdentity {
      reasons.append(
        try MedicalPresetCompatibilityReason(
          code: .unitMismatch,
          summary: "The supplied calibrated scalar unit is unsupported."
        )
      )
    }
    if !reasons.isEmpty {
      return result(
        presetIdentifier,
        presetVersion,
        presetContentIdentity,
        .unsupportedValueDomain,
        reasons
      )
    }

    if requiresExplicitCalibration {
      switch context.calibrationAvailability {
      case .unavailable:
        reasons.append(
          try MedicalPresetCompatibilityReason(
            code: .calibrationUnavailable,
            summary: "The required calibrated value transform is unavailable."
          )
        )
      case .ambiguous:
        reasons.append(
          try MedicalPresetCompatibilityReason(
            code: .calibrationAmbiguous,
            summary: "The required calibrated value transform is ambiguous."
          )
        )
      case .available(let provenance) where !provenance.isFullyExplicit:
        reasons.append(
          try MedicalPresetCompatibilityReason(
            code: .calibrationNotExplicit,
            summary: "The calibrated value transform is not fully explicit."
          )
        )
      case .available:
        break
      }
    }
    if !reasons.isEmpty {
      return result(
        presetIdentifier,
        presetVersion,
        presetContentIdentity,
        .unavailableCalibration,
        reasons
      )
    }

    let confirmed = Set(context.confirmedApplicability)
    for constraint in constraints where !confirmed.contains(constraint.identifier) {
      reasons.append(
        try MedicalPresetCompatibilityReason(
          code: .applicabilityConstraintUnconfirmed,
          summary: constraint.reason,
          constraintIdentifier: constraint.identifier
        )
      )
    }
    return result(
      presetIdentifier,
      presetVersion,
      presetContentIdentity,
      reasons.isEmpty ? .compatible : .compatibleWithConstraints,
      reasons
    )
  }

  private func result(
    _ identifier: MedicalSemanticIdentifier,
    _ version: MedicalPresetVersion,
    _ identity: MedicalPresentationContentIdentity,
    _ status: MedicalPresetCompatibilityStatus,
    _ reasons: [MedicalPresetCompatibilityReason]
  ) -> MedicalPresetCompatibilityResult {
    MedicalPresetCompatibilityResult(
      presetIdentifier: identifier,
      presetVersion: version,
      presetContentIdentity: identity,
      status: status,
      reasons: reasons
    )
  }
}
