// SPDX-License-Identifier: MIT

public enum MedicalModality: String, CaseIterable, Hashable, Sendable {
  case computedTomography
  case magneticResonance
  case positronEmissionTomography
  case nuclearMedicine
  case ultrasound
  case projectionRadiography
  case mammography
  case angiography
  case derivedMap
}

public enum MedicalScalarMeaning: String, CaseIterable, Hashable, Sendable {
  case hounsfieldUnit
  case relativeSignal
  case standardizedUptakeBodyWeight
  case relativeActivity
  case acousticIntensity
  case projectionAttenuation
  case quantitativeDerivedValue
}

public struct ModalitySemanticProfile: Hashable, Sendable {
  public let identifier: MedicalSemanticIdentifier
  public let modality: MedicalModality
  public let scalarMeaning: MedicalScalarMeaning
  public let isQuantitative: Bool
  public let requiresExplicitCalibration: Bool

  public init(
    identifier: MedicalSemanticIdentifier,
    modality: MedicalModality,
    scalarMeaning: MedicalScalarMeaning,
    isQuantitative: Bool,
    requiresExplicitCalibration: Bool
  ) {
    self.identifier = identifier
    self.modality = modality
    self.scalarMeaning = scalarMeaning
    self.isQuantitative = isQuantitative
    self.requiresExplicitCalibration = requiresExplicitCalibration
  }

  public static var computedTomographyHounsfield: ModalitySemanticProfile {
    get throws {
      ModalitySemanticProfile(
        identifier: try MedicalSemanticIdentifier("modality.ct.hounsfield"),
        modality: .computedTomography,
        scalarMeaning: .hounsfieldUnit,
        isQuantitative: true,
        requiresExplicitCalibration: true
      )
    }
  }

  public static var magneticResonanceRelativeSignal: ModalitySemanticProfile {
    get throws {
      ModalitySemanticProfile(
        identifier: try MedicalSemanticIdentifier("modality.mr.relative-signal"),
        modality: .magneticResonance,
        scalarMeaning: .relativeSignal,
        isQuantitative: false,
        requiresExplicitCalibration: false
      )
    }
  }

  public static var petSUVBodyWeight: ModalitySemanticProfile {
    get throws {
      ModalitySemanticProfile(
        identifier: try MedicalSemanticIdentifier("modality.pt.suvbw"),
        modality: .positronEmissionTomography,
        scalarMeaning: .standardizedUptakeBodyWeight,
        isQuantitative: true,
        requiresExplicitCalibration: true
      )
    }
  }

  public static var nuclearMedicineRelativeActivity: ModalitySemanticProfile {
    get throws {
      ModalitySemanticProfile(
        identifier: try MedicalSemanticIdentifier("modality.nm.relative-activity"),
        modality: .nuclearMedicine,
        scalarMeaning: .relativeActivity,
        isQuantitative: false,
        requiresExplicitCalibration: true
      )
    }
  }
}
