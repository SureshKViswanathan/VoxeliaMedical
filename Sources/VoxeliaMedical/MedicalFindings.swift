// SPDX-License-Identifier: MIT

import Foundation
import VoxeliaCore

public enum MedicalFindingSeverity: String, CaseIterable, Hashable, Sendable {
  case information
  case caution
  case refusal
}

public struct MedicalSafetyFinding: Hashable, Sendable {
  public let code: String
  public let severity: MedicalFindingSeverity
  public let summary: String

  public init(code: String, severity: MedicalFindingSeverity, summary: String) throws {
    guard code.range(of: #"^VOX-MED-F[0-9]{3}$"#, options: .regularExpression) != nil else {
      throw MedicalContractError.invalidText(field: .identifier)
    }
    self.code = code
    self.severity = severity
    self.summary = try validateMedicalText(summary, field: .findingSummary)
  }
}

public enum MedicalRefusalRegistry {
  private static let rows: [(String, VoxeliaRefusalSeverity, String)] = [
    ("VOX-MED-001", .operational, "invalidText"),
    ("VOX-MED-002", .safety, "nonFiniteMeasurement"),
    ("VOX-MED-003", .safety, "negativeUncertainty"),
    ("VOX-MED-004", .safety, "incompatibleMeasurementUnits"),
    ("VOX-MED-005", .safety, "invalidOpacityRange"),
    ("VOX-MED-006", .safety, "tooFewRegistrationLandmarks"),
    ("VOX-MED-007", .safety, "invalidRegistrationThreshold"),
    ("VOX-MED-008", .operational, "duplicatePresetIdentifier"),
    ("VOX-MED-009", .safety, "presetModalityMismatch"),
    ("VOX-MED-010", .operational, "emptyPresetCatalog"),
    ("VOX-MED-011", .safety, "scalarComponentRequired"),
    ("VOX-MED-012", .safety, "incompatibleInputModality"),
    ("VOX-MED-013", .safety, "incompatibleCoordinateConvention"),
    ("VOX-MED-014", .safety, "explicitCalibrationRequired"),
    ("VOX-MED-015", .safety, "invalidWindowLevel"),
  ]

  public static let all: [VoxeliaRefusalIdentity] = rows.map {
    VoxeliaRefusalIdentity(
      code: $0.0,
      severity: $0.1,
      typeName: "MedicalContractError",
      caseName: $0.2
    )
  }

  public static func identity(for error: any Error) -> VoxeliaRefusalIdentity? {
    guard let medicalError = error as? MedicalContractError else { return nil }
    let index: Int
    switch medicalError {
    case .invalidText: index = 0
    case .nonFiniteMeasurement: index = 1
    case .negativeUncertainty: index = 2
    case .incompatibleMeasurementUnits: index = 3
    case .invalidOpacityRange: index = 4
    case .tooFewRegistrationLandmarks: index = 5
    case .invalidRegistrationThreshold: index = 6
    case .duplicatePresetIdentifier: index = 7
    case .presetModalityMismatch: index = 8
    case .emptyPresetCatalog: index = 9
    case .scalarComponentRequired: index = 10
    case .incompatibleInputModality: index = 11
    case .incompatibleCoordinateConvention: index = 12
    case .explicitCalibrationRequired: index = 13
    case .invalidWindowLevel: index = 14
    }
    return all[index]
  }

  public static func describe(_ error: any Error) -> String {
    guard let identity = identity(for: error) else {
      return String(describing: error)
    }
    return "[\(identity.code)] \(String(describing: error))"
  }
}
