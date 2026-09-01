// SPDX-License-Identifier: MIT

import Foundation
import VoxeliaCore

/// Semantic version of a curated Medical presentation definition. This is
/// independent of the package version and changes only when the definition
/// itself changes.
public struct MedicalPresetVersion: Hashable, Sendable, CustomStringConvertible {
  public let major: UInt32
  public let minor: UInt32
  public let patch: UInt32

  public init(major: UInt32, minor: UInt32, patch: UInt32) throws {
    guard major > 0 else {
      throw MedicalPresentationContractError.invalidPresetVersion
    }
    self.major = major
    self.minor = minor
    self.patch = patch
  }

  public static var version1: Self {
    get throws { try Self(major: 1, minor: 0, patch: 0) }
  }

  public var description: String { "\(major).\(minor).\(patch)" }
}

public enum MedicalPresentationTextField: String, CaseIterable, Hashable, Sendable {
  case displayName
  case constraintReason
  case compatibilityReason
}

public enum MedicalPresentationContractError: Error, Equatable, Sendable {
  case invalidPresetVersion
  case invalidText(field: MedicalPresentationTextField)
  case invalidDisplayProbe
  case duplicateApplicabilityConstraint(String)
  case incompatiblePresentationComponents
  case missingResolvedMaterial
}

/// Additive refusal namespace for Medical presentation definitions. The
/// historical `VOX-MED-*` registry remains byte-for-byte and semantically
/// unchanged.
public enum MedicalPresentationRefusalRegistry {
  private static let rows: [(String, VoxeliaRefusalSeverity, String)] = [
    ("VOX-MEDP-001", .operational, "invalidPresetVersion"),
    ("VOX-MEDP-002", .operational, "invalidText"),
    ("VOX-MEDP-003", .safety, "invalidDisplayProbe"),
    ("VOX-MEDP-004", .operational, "duplicateApplicabilityConstraint"),
    ("VOX-MEDP-005", .safety, "incompatiblePresentationComponents"),
    ("VOX-MEDP-006", .safety, "missingResolvedMaterial"),
  ]

  public static let all: [VoxeliaRefusalIdentity] = rows.map {
    VoxeliaRefusalIdentity(
      code: $0.0,
      severity: $0.1,
      typeName: "MedicalPresentationContractError",
      caseName: $0.2
    )
  }

  public static func identity(
    for error: MedicalPresentationContractError
  ) -> VoxeliaRefusalIdentity {
    switch error {
    case .invalidPresetVersion: all[0]
    case .invalidText: all[1]
    case .invalidDisplayProbe: all[2]
    case .duplicateApplicabilityConstraint: all[3]
    case .incompatiblePresentationComponents: all[4]
    case .missingResolvedMaterial: all[5]
    }
  }
}

/// Provenance of a curated definition. The Core identity is payload-free and
/// exposes no Medical vocabulary across the Core boundary.
public struct MedicalPresetProvenance: Hashable, Sendable {
  public let sourceIdentifier: MedicalSemanticIdentifier
  public let sourceVersion: MedicalPresetVersion
  public let attribution: MedicalPresetAttribution
  public let coreIdentity: ScalarProvenanceIdentity

  public init(
    sourceIdentifier: MedicalSemanticIdentifier,
    sourceVersion: MedicalPresetVersion,
    attribution: MedicalPresetAttribution
  ) throws {
    self.sourceIdentifier = sourceIdentifier
    self.sourceVersion = sourceVersion
    self.attribution = attribution

    var encoder = CanonicalDigestEncoder(
      domain: try VoxeliaDigestDomain("voxelia.medical.preset-provenance-payload.v1")
    )
    encoder.append(sourceIdentifier.rawValue)
    encoder.append(sourceVersion.major)
    encoder.append(sourceVersion.minor)
    encoder.append(sourceVersion.patch)
    encoder.append(attribution.title)
    encoder.append(attribution.author)
    encoder.append(attribution.licenceIdentifier)
    encoder.append(attribution.referenceStep)
    coreIdentity = try ScalarProvenanceIdentity(
      opaqueIdentity: VoxeliaOpaqueIdentity(
        domain: try VoxeliaDigestDomain("voxelia.medical.preset-provenance.v1"),
        canonicalPayload: encoder.finalize().bytes
      )
    )
  }
}

/// Versioned, deterministic identity shared by the new display, material and
/// combined presentation definitions.
public struct MedicalPresentationContentIdentity: Hashable, Sendable,
  CustomStringConvertible
{
  public static let currentSchemaVersion: UInt32 = 1

  public let schemaVersion: UInt32
  public let digest: VoxeliaDigest

  init(
    domain: String,
    encode: (inout CanonicalDigestEncoder) throws -> Void
  ) throws {
    schemaVersion = Self.currentSchemaVersion
    var encoder = CanonicalDigestEncoder(domain: try VoxeliaDigestDomain(domain))
    encoder.append(schemaVersion)
    try encode(&encoder)
    digest = encoder.finalize()
  }

  public var description: String {
    "medical-presentation-v\(schemaVersion):\(digest.hex)"
  }
}

func validateMedicalPresentationText(
  _ value: String,
  field: MedicalPresentationTextField
) throws -> String {
  let utf8 = Array(value.utf8)
  guard !utf8.isEmpty,
    utf8.count <= 512,
    value == value.trimmingCharacters(in: .whitespacesAndNewlines),
    !value.contains("\n"),
    !value.contains("\r"),
    !value.contains("\0")
  else {
    throw MedicalPresentationContractError.invalidText(field: field)
  }
  return value
}
