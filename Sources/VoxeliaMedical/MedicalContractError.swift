// SPDX-License-Identifier: MIT

import Foundation

#if !arch(arm64)
  #error("VoxeliaMedical supports ARM64 only.")
#endif

#if !(os(macOS) || os(iOS) || os(tvOS) || os(visionOS))
  #error("VoxeliaMedical supports only macOS, iOS, tvOS and visionOS.")
#endif

public enum MedicalTextField: String, CaseIterable, Hashable, Sendable {
  case identifier
  case intendedMeaning
  case attributionTitle
  case attributionAuthor
  case licenceIdentifier
  case referenceStep
  case findingSummary
  case probeLabel
}

public enum MedicalContractError: Error, Equatable, Sendable {
  case invalidText(field: MedicalTextField)
  case nonFiniteMeasurement
  case negativeUncertainty
  case incompatibleMeasurementUnits
  case invalidOpacityRange
  case tooFewRegistrationLandmarks(observed: Int, required: Int)
  case invalidRegistrationThreshold
  case duplicatePresetIdentifier(String)
  case presetModalityMismatch
  case emptyPresetCatalog
  case scalarComponentRequired
  case incompatibleInputModality(expected: MedicalModality, observed: MedicalModality)
  case incompatibleCoordinateConvention(expected: String, observed: String)
  case explicitCalibrationRequired
  case invalidWindowLevel
}

func validateMedicalText(_ value: String, field: MedicalTextField) throws -> String {
  let utf8 = Array(value.utf8)
  guard !utf8.isEmpty,
    utf8.count <= 512,
    value == value.trimmingCharacters(in: .whitespacesAndNewlines),
    !value.contains("\n"),
    !value.contains("\r"),
    !value.contains("\0")
  else {
    throw MedicalContractError.invalidText(field: field)
  }
  return value
}
