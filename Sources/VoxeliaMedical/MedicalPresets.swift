// SPDX-License-Identifier: MIT

import VoxeliaRendering

public struct MedicalPresetAttribution: Hashable, Sendable {
  public let title: String
  public let author: String
  public let licenceIdentifier: String
  public let referenceStep: String

  public init(
    title: String,
    author: String,
    licenceIdentifier: String,
    referenceStep: String
  ) throws {
    self.title = try validateMedicalText(title, field: .attributionTitle)
    self.author = try validateMedicalText(author, field: .attributionAuthor)
    self.licenceIdentifier = try validateMedicalText(
      licenceIdentifier,
      field: .licenceIdentifier
    )
    self.referenceStep = try validateMedicalText(referenceStep, field: .referenceStep)
  }
}

public struct MedicalTissueProbe: Hashable, Sendable {
  public let label: String
  public let calibratedScalar: Double
  public let minimumOpacity: Double
  public let maximumOpacity: Double

  public init(
    label: String,
    calibratedScalar: Double,
    minimumOpacity: Double,
    maximumOpacity: Double
  ) throws {
    guard calibratedScalar.isFinite,
      minimumOpacity.isFinite,
      maximumOpacity.isFinite,
      minimumOpacity >= 0,
      maximumOpacity <= 1,
      minimumOpacity <= maximumOpacity
    else {
      throw MedicalContractError.invalidOpacityRange
    }
    self.label = try validateMedicalText(label, field: .probeLabel)
    self.calibratedScalar = calibratedScalar
    self.minimumOpacity = minimumOpacity
    self.maximumOpacity = maximumOpacity
  }
}

public struct MedicalValidationProfile: Hashable, Sendable {
  public let identifier: MedicalSemanticIdentifier
  public let modality: MedicalModality
  public let probes: [MedicalTissueProbe]

  public init(
    identifier: MedicalSemanticIdentifier,
    modality: MedicalModality,
    probes: [MedicalTissueProbe]
  ) {
    self.identifier = identifier
    self.modality = modality
    self.probes = probes
  }
}

/// Backward-compatible material-only preset facade retained for existing
/// consumers. Despite its historical name, `transferFunction` is an optional
/// 3D RGBA/opacity material definition; it is not a scalar window or VOI
/// mapping. New composition should use `MedicalPresentationPreset`.
public struct MedicalRenderingPreset: Hashable, Sendable {
  public let identifier: MedicalSemanticIdentifier
  public let contentIdentity: MedicalPresetContentIdentity
  public let intendedMeaning: String
  public let modalityProfile: ModalitySemanticProfile
  public let attribution: MedicalPresetAttribution
  public let validationProfile: MedicalValidationProfile
  public let transferFunction: RenderTransferFunction

  public init(
    identifier: MedicalSemanticIdentifier,
    intendedMeaning: String,
    modalityProfile: ModalitySemanticProfile,
    attribution: MedicalPresetAttribution,
    validationProfile: MedicalValidationProfile,
    controlPoints: [RenderTransferControlPoint]
  ) throws {
    guard validationProfile.modality == modalityProfile.modality else {
      throw MedicalContractError.presetModalityMismatch
    }
    let validatedMeaning = try validateMedicalText(
      intendedMeaning,
      field: .intendedMeaning
    )
    let transferFunction = try RenderTransferFunction(controlPoints: controlPoints)
    self.identifier = identifier
    self.intendedMeaning = validatedMeaning
    self.modalityProfile = modalityProfile
    self.attribution = attribution
    self.validationProfile = validationProfile
    self.transferFunction = transferFunction
    self.contentIdentity = try MedicalPresetContentIdentity(
      identifier: identifier,
      intendedMeaning: validatedMeaning,
      modalityProfile: modalityProfile,
      attribution: attribution,
      validationProfile: validationProfile,
      transferFunctionIdentity: transferFunction.contentIdentity
    )
  }

  public func validateIntent() throws -> [MedicalSafetyFinding] {
    var findings: [MedicalSafetyFinding] = []
    for probe in validationProfile.probes {
      let opacity = try transferFunction.classify(probe.calibratedScalar).opacity
      if opacity < probe.minimumOpacity || opacity > probe.maximumOpacity {
        findings.append(
          try MedicalSafetyFinding(
            code: "VOX-MED-F001",
            severity: .refusal,
            summary: "Preset opacity violates its declared tissue-intent profile."
          )
        )
      }
    }
    return findings
  }
}

public struct MedicalPresetCatalog: Hashable, Sendable {
  public let presets: [MedicalRenderingPreset]

  public init(presets: [MedicalRenderingPreset]) throws {
    guard !presets.isEmpty else { throw MedicalContractError.emptyPresetCatalog }
    var identifiers = Set<MedicalSemanticIdentifier>()
    for preset in presets where !identifiers.insert(preset.identifier).inserted {
      throw MedicalContractError.duplicatePresetIdentifier(preset.identifier.rawValue)
    }
    self.presets = presets
  }

  public func preset(identifier: MedicalSemanticIdentifier) -> MedicalRenderingPreset? {
    presets.first { $0.identifier == identifier }
  }

  public static var computedTomography: MedicalPresetCatalog {
    get throws {
      try MedicalPresetCatalog(presets: [
        MedicalPresetLibrary.computedTomographyLung(),
        MedicalPresetLibrary.computedTomographySoftTissue(),
        MedicalPresetLibrary.computedTomographyBone(),
      ])
    }
  }
}

public enum MedicalPresetLibrary {
  public static func computedTomographyLung() throws -> MedicalRenderingPreset {
    try preset(
      identifier: "preset.ct.lung",
      meaning: "Calibrated-HU emphasis of aerated lung while suppressing soft tissue and bone.",
      probes: [
        probe("aerated lung", -700, 0.04, 0.20),
        probe("soft tissue", 40, 0, 0.02),
        probe("cortical bone", 700, 0, 0.02),
      ],
      points: [
        point(-1024, 0.55, 0.75, 1.00, 0),
        point(-950, 0.55, 0.75, 1.00, 0.02),
        point(-700, 0.72, 0.86, 1.00, 0.10),
        point(-450, 0.82, 0.90, 1.00, 0.02),
        point(-100, 0.82, 0.90, 1.00, 0),
        point(1200, 0.82, 0.90, 1.00, 0),
      ]
    )
  }

  public static func computedTomographySoftTissue() throws -> MedicalRenderingPreset {
    try preset(
      identifier: "preset.ct.soft-tissue",
      meaning:
        "Calibrated-HU emphasis of soft tissue with high-density structures kept transparent.",
      probes: [
        probe("aerated lung", -700, 0, 0.01),
        probe("soft tissue", 40, 0.10, 0.25),
        probe("cortical bone", 700, 0, 0.01),
      ],
      points: [
        point(-1024, 0.95, 0.62, 0.55, 0),
        point(-120, 0.95, 0.62, 0.55, 0),
        point(-40, 0.95, 0.62, 0.55, 0.04),
        point(40, 1.00, 0.72, 0.62, 0.16),
        point(100, 1.00, 0.84, 0.72, 0.20),
        point(220, 1.00, 0.84, 0.72, 0.02),
        point(400, 1.00, 0.84, 0.72, 0),
        point(1500, 1.00, 0.84, 0.72, 0),
      ]
    )
  }

  /// Bone material revision 1.1.0 (2026-09-07): opacity begins at +200 HU, not
  /// +120 HU. Thin-slice clinical CT carries tens of Hounsfield units of
  /// quantum noise per voxel; with the onset at +120 HU the positive tail of
  /// that noise in dense soft tissue accumulated along every ray into a veil
  /// over the mineralised anatomy. The new onset clears enhanced parenchyma
  /// (validated at +150 HU) while every knot from +250 HU upward, and so the
  /// cortical and trabecular appearance, is unchanged.
  public static func computedTomographyBone() throws -> MedicalRenderingPreset {
    try preset(
      identifier: "preset.ct.bone",
      meaning:
        "Calibrated-HU emphasis of mineralised tissue while suppressing air and soft tissue.",
      probes: [
        probe("aerated lung", -700, 0, 0.01),
        probe("soft tissue", 40, 0, 0.02),
        probe("enhanced parenchyma", 150, 0, 0),
        probe("cortical bone", 700, 0.45, 0.75),
      ],
      points: [
        point(-1024, 1.00, 0.86, 0.66, 0),
        point(200, 1.00, 0.86, 0.66, 0),
        point(250, 1.00, 0.82, 0.58, 0.04),
        point(450, 1.00, 0.86, 0.65, 0.25),
        point(700, 1.00, 0.92, 0.78, 0.60),
        point(1500, 1.00, 0.98, 0.92, 0.92),
      ]
    )
  }

  private static func preset(
    identifier: String,
    meaning: String,
    probes: [MedicalTissueProbe],
    points: [RenderTransferControlPoint]
  ) throws -> MedicalRenderingPreset {
    let id = try MedicalSemanticIdentifier(identifier)
    return try MedicalRenderingPreset(
      identifier: id,
      intendedMeaning: meaning,
      modalityProfile: .computedTomographyHounsfield,
      attribution: MedicalPresetAttribution(
        title: "Voxelia PH10 independently authored CT preset",
        author: "Raster Images India Private Ltd",
        licenceIdentifier: "MIT",
        referenceStep:
          "Apply the listed control points directly in calibrated Hounsfield units; do not substitute, clamp, or infer a required tissue band."
      ),
      validationProfile: MedicalValidationProfile(
        identifier: try MedicalSemanticIdentifier("validation.\(id.rawValue)"),
        modality: .computedTomography,
        probes: probes
      ),
      controlPoints: points
    )
  }

  private static func probe(
    _ label: String,
    _ scalar: Double,
    _ minimum: Double,
    _ maximum: Double
  ) throws -> MedicalTissueProbe {
    try MedicalTissueProbe(
      label: label,
      calibratedScalar: scalar,
      minimumOpacity: minimum,
      maximumOpacity: maximum
    )
  }

  private static func point(
    _ scalar: Double,
    _ red: Double,
    _ green: Double,
    _ blue: Double,
    _ opacity: Double
  ) throws -> RenderTransferControlPoint {
    RenderTransferControlPoint(
      scalar: scalar,
      value: try RenderLinearRGBA(
        red: red,
        green: green,
        blue: blue,
        opacity: opacity
      )
    )
  }
}
