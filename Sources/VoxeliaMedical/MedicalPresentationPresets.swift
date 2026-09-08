// SPDX-License-Identifier: MIT

import VoxeliaCore
import VoxeliaRendering

public struct MedicalDisplayProbe: Hashable, Sendable {
  public let label: String
  public let calibratedScalar: Double
  public let expectedOutput: Double
  public let tolerance: Double

  public init(
    label: String,
    calibratedScalar: Double,
    expectedOutput: Double,
    tolerance: Double
  ) throws {
    guard calibratedScalar.isFinite,
      expectedOutput.isFinite,
      (0...1).contains(expectedOutput),
      tolerance.isFinite,
      tolerance >= 0,
      tolerance <= 1
    else {
      throw MedicalPresentationContractError.invalidDisplayProbe
    }
    self.label = try validateMedicalText(label, field: .probeLabel)
    self.calibratedScalar = calibratedScalar == 0 ? 0 : calibratedScalar
    self.expectedOutput = expectedOutput == 0 ? 0 : expectedOutput
    self.tolerance = tolerance == 0 ? 0 : tolerance
  }
}

public struct MedicalDisplayValidationProfile: Hashable, Sendable {
  public let identifier: MedicalSemanticIdentifier
  public let modality: MedicalModality
  public let probes: [MedicalDisplayProbe]

  public init(
    identifier: MedicalSemanticIdentifier,
    modality: MedicalModality,
    probes: [MedicalDisplayProbe]
  ) {
    self.identifier = identifier
    self.modality = modality
    self.probes = probes
  }
}

/// Curated scalar display definition. It owns only medically named policy;
/// exact window/LUT/transfer mathematics remain in Core.
public struct MedicalDisplayPreset: Hashable, Sendable {
  public let identifier: MedicalSemanticIdentifier
  public let version: MedicalPresetVersion
  public let contentIdentity: MedicalPresentationContentIdentity
  public let displayName: String
  public let intendedMeaning: String
  public let modalityProfile: ModalitySemanticProfile
  public let valueRequirement: MedicalPresetValueRequirement
  public let mapping: ScalarDisplayMapping
  public let provenance: MedicalPresetProvenance
  public let validationProfile: MedicalDisplayValidationProfile
  public let applicabilityConstraints: [MedicalPresetApplicabilityConstraint]

  public init(
    identifier: MedicalSemanticIdentifier,
    version: MedicalPresetVersion,
    displayName: String,
    intendedMeaning: String,
    modalityProfile: ModalitySemanticProfile,
    valueRequirement: MedicalPresetValueRequirement,
    mapping: ScalarDisplayMapping,
    provenance: MedicalPresetProvenance,
    validationProfile: MedicalDisplayValidationProfile,
    applicabilityConstraints: [MedicalPresetApplicabilityConstraint] = []
  ) throws {
    guard modalityProfile.modality == valueRequirement.modality,
      validationProfile.modality == valueRequirement.modality
    else {
      throw MedicalPresentationContractError.incompatiblePresentationComponents
    }
    let orderedConstraints = applicabilityConstraints.sorted {
      $0.identifier.rawValue < $1.identifier.rawValue
    }
    for pair in zip(orderedConstraints, orderedConstraints.dropFirst())
    where pair.0.identifier == pair.1.identifier {
      throw MedicalPresentationContractError.duplicateApplicabilityConstraint(
        pair.0.identifier.rawValue
      )
    }
    let validatedDisplayName = try validateMedicalPresentationText(
      displayName,
      field: .displayName
    )
    let validatedMeaning = try validateMedicalText(intendedMeaning, field: .intendedMeaning)
    let identity = try MedicalPresentationContentIdentity(
      domain: "voxelia.medical.display-preset.v1"
    ) { encoder in
      encoder.append(identifier.rawValue)
      append(version, to: &encoder)
      encoder.append(validatedDisplayName)
      encoder.append(validatedMeaning)
      append(modalityProfile, to: &encoder)
      append(valueRequirement, to: &encoder)
      encoder.append(mapping.contentIdentity)
      append(provenance, to: &encoder)
      encoder.append(validationProfile.identifier.rawValue)
      encoder.append(validationProfile.modality.rawValue)
      encoder.append(UInt64(validationProfile.probes.count))
      for probe in validationProfile.probes {
        encoder.append(probe.label)
        try encoder.append(probe.calibratedScalar)
        try encoder.append(probe.expectedOutput)
        try encoder.append(probe.tolerance)
      }
      encoder.append(UInt64(orderedConstraints.count))
      for constraint in orderedConstraints {
        encoder.append(constraint.identifier.rawValue)
        encoder.append(constraint.reason)
      }
    }

    self.identifier = identifier
    self.version = version
    contentIdentity = identity
    self.displayName = validatedDisplayName
    self.intendedMeaning = validatedMeaning
    self.modalityProfile = modalityProfile
    self.valueRequirement = valueRequirement
    self.mapping = mapping
    self.provenance = provenance
    self.validationProfile = validationProfile
    self.applicabilityConstraints = orderedConstraints
  }

  public func compatibility(
    in context: MedicalDisplayContext
  ) throws -> MedicalPresetCompatibilityResult {
    try valueRequirement.compatibility(
      presetIdentifier: identifier,
      presetVersion: version,
      presetContentIdentity: contentIdentity,
      constraints: applicabilityConstraints,
      context: context
    )
  }

  public func validateMapping() throws -> [MedicalSafetyFinding] {
    var findings: [MedicalSafetyFinding] = []
    for probe in validationProfile.probes {
      let output = try mapping.apply(to: probe.calibratedScalar)
      if abs(output - probe.expectedOutput) > probe.tolerance {
        findings.append(
          try MedicalSafetyFinding(
            code: "VOX-MED-F002",
            severity: .refusal,
            summary: "Display mapping violates its declared analytical probe profile."
          )
        )
      }
    }
    return findings
  }
}

/// Medical-owned confidence policy for the Core physical-gradient headlight.
///
/// Core measures gradients in calibrated units per millimetre and has no
/// opinion about which magnitudes carry anatomical surface direction; Medical
/// owns that meaning for its modality. Below the ramp a gradient is treated as
/// acquisition noise and the sample keeps its unshaded material colour, which
/// removes the grain and flicker that random normals otherwise composite into
/// homogeneous tissue. Tissue interfaces with gradients at or above the ramp
/// keep the full headlight. Numeric validation is delegated to Core's
/// `RenderHeadlightPolicy` so the two contracts cannot drift.
public struct MedicalSurfaceShadingPolicy: Hashable, Sendable {
  /// Gradient magnitude, in calibrated units per millimetre, at which the
  /// headlight reaches full strength.
  public let gradientConfidenceRamp: Double
  /// Central-difference half-width in voxels used for the surface normal.
  public let gradientStencilRadius: Int
  /// Alternate half-width used only by an explicit preview quality commitment.
  public let previewGradientStencilRadius: Int?
  /// Core reconstruction applied only to the surface-lighting scalar field.
  public let gradientFieldFilter: RenderGradientFieldFilter
  /// Human-readable justification of the chosen values.
  public let rationale: String
  public let contentIdentity: MedicalPresentationContentIdentity

  public init(
    gradientConfidenceRamp: Double,
    gradientStencilRadius: Int,
    rationale: String,
    previewGradientStencilRadius: Int? = nil,
    gradientFieldFilter: RenderGradientFieldFilter = .none
  ) throws {
    let core = try RenderHeadlightPolicy(
      gradientConfidenceRamp: gradientConfidenceRamp,
      gradientStencilRadius: gradientStencilRadius,
      previewGradientStencilRadius: previewGradientStencilRadius,
      gradientFieldFilter: gradientFieldFilter
    )
    let validatedRationale = try validateMedicalText(rationale, field: .intendedMeaning)
    contentIdentity = try MedicalPresentationContentIdentity(
      domain: "voxelia.medical.surface-shading-policy.v1"
    ) { encoder in
      encoder.append(core.contentIdentity)
      encoder.append(validatedRationale)
    }
    self.gradientConfidenceRamp = core.gradientConfidenceRamp
    self.gradientStencilRadius = core.gradientStencilRadius
    self.previewGradientStencilRadius = core.previewGradientStencilRadius
    self.gradientFieldFilter = core.gradientFieldFilter
    self.rationale = validatedRationale
  }

  public func coreHeadlightPolicy() throws -> RenderHeadlightPolicy {
    try RenderHeadlightPolicy(
      gradientConfidenceRamp: gradientConfidenceRamp,
      gradientStencilRadius: gradientStencilRadius,
      previewGradientStencilRadius: previewGradientStencilRadius,
      gradientFieldFilter: gradientFieldFilter
    )
  }
}

/// Optional 3D RGBA/opacity material definition. It is not a display window
/// and cannot replace a scalar display mapping.
public struct MedicalVolumeMaterialPreset: Hashable, Sendable {
  public let identifier: MedicalSemanticIdentifier
  public let version: MedicalPresetVersion
  public let contentIdentity: MedicalPresentationContentIdentity
  public let intendedMeaning: String
  public let modalityProfile: ModalitySemanticProfile
  public let valueRequirement: MedicalPresetValueRequirement
  public let transferFunction: RenderTransferFunction
  public let scalarBinding: RenderMaterialScalarBinding
  public let provenance: MedicalPresetProvenance
  public let validationProfile: MedicalValidationProfile
  /// Optional Medical-owned headlight confidence. Absent keeps the v1
  /// material identity and Core's historical hard shading.
  public let surfaceShading: MedicalSurfaceShadingPolicy?

  public init(
    identifier: MedicalSemanticIdentifier,
    version: MedicalPresetVersion,
    intendedMeaning: String,
    modalityProfile: ModalitySemanticProfile,
    valueRequirement: MedicalPresetValueRequirement,
    transferFunction: RenderTransferFunction,
    scalarBinding: RenderMaterialScalarBinding,
    provenance: MedicalPresetProvenance,
    validationProfile: MedicalValidationProfile,
    surfaceShading: MedicalSurfaceShadingPolicy? = nil
  ) throws {
    guard modalityProfile.modality == valueRequirement.modality,
      validationProfile.modality == valueRequirement.modality
    else {
      throw MedicalPresentationContractError.incompatiblePresentationComponents
    }
    let validatedMeaning = try validateMedicalText(intendedMeaning, field: .intendedMeaning)
    let identity = try MedicalPresentationContentIdentity(
      domain: surfaceShading == nil
        ? "voxelia.medical.volume-material-preset.v1"
        : "voxelia.medical.volume-material-preset.v2"
    ) { encoder in
      encoder.append(identifier.rawValue)
      append(version, to: &encoder)
      encoder.append(validatedMeaning)
      append(modalityProfile, to: &encoder)
      append(valueRequirement, to: &encoder)
      encoder.append(transferFunction.contentIdentity)
      append(scalarBinding, to: &encoder)
      append(provenance, to: &encoder)
      try append(validationProfile, to: &encoder)
      if let surfaceShading {
        encoder.append(surfaceShading.contentIdentity.digest)
      }
    }

    self.identifier = identifier
    self.version = version
    contentIdentity = identity
    self.intendedMeaning = validatedMeaning
    self.modalityProfile = modalityProfile
    self.valueRequirement = valueRequirement
    self.transferFunction = transferFunction
    self.scalarBinding = scalarBinding
    self.provenance = provenance
    self.validationProfile = validationProfile
    self.surfaceShading = surfaceShading
  }

  public func coreMapping() throws -> RenderMaterialMapping {
    try RenderMaterialMapping(
      transferFunction: transferFunction,
      scalarBinding: scalarBinding,
      headlightPolicy: surfaceShading?.coreHeadlightPolicy()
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

/// Combined Medical definition. Selection remains an application decision and
/// the resolved immutable mapping is owned by Core.
public struct MedicalPresentationPreset: Hashable, Sendable {
  public let identifier: MedicalSemanticIdentifier
  public let version: MedicalPresetVersion
  public let contentIdentity: MedicalPresentationContentIdentity
  public let display: MedicalDisplayPreset
  public let material: MedicalVolumeMaterialPreset?

  public init(
    identifier: MedicalSemanticIdentifier,
    version: MedicalPresetVersion,
    display: MedicalDisplayPreset,
    material: MedicalVolumeMaterialPreset?
  ) throws {
    guard version == display.version,
      material?.version == nil || material?.version == version,
      material?.valueRequirement == nil || material?.valueRequirement == display.valueRequirement
    else {
      throw MedicalPresentationContractError.incompatiblePresentationComponents
    }
    let identity = try MedicalPresentationContentIdentity(
      domain: "voxelia.medical.presentation-preset.v1"
    ) { encoder in
      encoder.append(identifier.rawValue)
      append(version, to: &encoder)
      encoder.append(display.contentIdentity.digest)
      encoder.append(material != nil)
      if let material { encoder.append(material.contentIdentity.digest) }
    }
    self.identifier = identifier
    self.version = version
    contentIdentity = identity
    self.display = display
    self.material = material
  }

  public func compatibility(
    in context: MedicalDisplayContext
  ) throws -> MedicalPresetCompatibilityResult {
    let result = try display.compatibility(in: context)
    return MedicalPresetCompatibilityResult(
      presetIdentifier: identifier,
      presetVersion: version,
      presetContentIdentity: contentIdentity,
      status: result.status,
      reasons: result.reasons
    )
  }

  public func resolve(in context: MedicalDisplayContext) throws -> MedicalPresetResolution {
    let compatibility = try compatibility(in: context)
    guard compatibility.isResolvable else {
      return MedicalPresetResolution(
        presetIdentifier: identifier,
        presetVersion: version,
        presetContentIdentity: contentIdentity,
        compatibility: compatibility,
        mapping: nil
      )
    }
    let mapping = try ScalarPresentationMapping(
      displayMapping: display.mapping,
      materialMapping: try material?.coreMapping(),
      origin: PresentationMappingOrigin(
        classification: .catalogueDefined,
        provenance: display.provenance.coreIdentity
      ),
      fidelity: .exact
    )
    return MedicalPresetResolution(
      presetIdentifier: identifier,
      presetVersion: version,
      presetContentIdentity: contentIdentity,
      compatibility: compatibility,
      mapping: mapping
    )
  }
}

public struct MedicalPresetResolution: Hashable, Sendable {
  public let presetIdentifier: MedicalSemanticIdentifier
  public let presetVersion: MedicalPresetVersion
  public let presetContentIdentity: MedicalPresentationContentIdentity
  public let compatibility: MedicalPresetCompatibilityResult
  public let mapping: ScalarPresentationMapping?

  init(
    presetIdentifier: MedicalSemanticIdentifier,
    presetVersion: MedicalPresetVersion,
    presetContentIdentity: MedicalPresentationContentIdentity,
    compatibility: MedicalPresetCompatibilityResult,
    mapping: ScalarPresentationMapping?
  ) {
    self.presetIdentifier = presetIdentifier
    self.presetVersion = presetVersion
    self.presetContentIdentity = presetContentIdentity
    self.compatibility = compatibility
    self.mapping = mapping
  }
}

public struct MedicalPresentationPresetCatalog: Hashable, Sendable {
  public let presets: [MedicalPresentationPreset]

  public init(presets: [MedicalPresentationPreset]) throws {
    guard !presets.isEmpty else { throw MedicalContractError.emptyPresetCatalog }
    var identifiers = Set<MedicalSemanticIdentifier>()
    for preset in presets where !identifiers.insert(preset.identifier).inserted {
      throw MedicalContractError.duplicatePresetIdentifier(preset.identifier.rawValue)
    }
    self.presets = presets
  }

  public func preset(identifier: MedicalSemanticIdentifier) -> MedicalPresentationPreset? {
    presets.first { $0.identifier == identifier }
  }

  public static var computedTomography: Self {
    get throws {
      try Self(presets: [
        MedicalPresentationPresetLibrary.computedTomographyLung(),
        MedicalPresentationPresetLibrary.computedTomographySoftTissue(),
        MedicalPresentationPresetLibrary.computedTomographyBone(),
        MedicalPresentationPresetLibrary.computedTomographyBrain(),
      ])
    }
  }
}

public enum MedicalPresentationPresetLibrary {
  /// Headlight confidence for parenchymal and soft-tissue materials. Thin-slice
  /// clinical CT carries tens of Hounsfield units of quantum noise per voxel;
  /// over a two-voxel central-difference baseline that noise stays well below
  /// 200 HU/mm, while air/tissue and fat/muscle interfaces exceed it.
  public static func softTissueSurfaceShading() throws -> MedicalSurfaceShadingPolicy {
    try MedicalSurfaceShadingPolicy(
      gradientConfidenceRamp: 200,
      gradientStencilRadius: 2,
      rationale:
        "Treat gradients below 200 HU per millimetre over a two-voxel baseline as acquisition noise with no tissue surface direction; keep full headlight shading at and above it."
    )
  }

  /// Bone uses a separately filtered field for surface direction, reducing
  /// voxel-scale contouring without filtering classification or opacity.
  /// The same field supplies primary and explicitly selected preview shading.
  public static func boneSurfaceShading() throws -> MedicalSurfaceShadingPolicy {
    try MedicalSurfaceShadingPolicy(
      gradientConfidenceRamp: 0,
      gradientStencilRadius: 1,
      rationale:
        "Use seven-tap binomial reconstruction only for Bone surface lighting to reduce voxel-scale normal contouring; retain calibrated image values, material opacity, colours and the scalar window.",
      previewGradientStencilRadius: 2,
      gradientFieldFilter: .binomialSevenTap
    )
  }

  public static func computedTomographyLung() throws -> MedicalPresentationPreset {
    try make(
      identifier: "preset.ct.lung",
      displayName: "Lung",
      centre: -600,
      width: 1500,
      legacyMaterial: MedicalPresetLibrary.computedTomographyLung(),
      surfaceShading: softTissueSurfaceShading()
    )
  }

  public static func computedTomographySoftTissue() throws -> MedicalPresentationPreset {
    try make(
      identifier: "preset.ct.soft-tissue",
      displayName: "Soft Tissue",
      centre: 40,
      width: 400,
      legacyMaterial: MedicalPresetLibrary.computedTomographySoftTissue(),
      surfaceShading: softTissueSurfaceShading()
    )
  }

  /// Revision 1.3.0 filters only the field used to calculate surface lighting.
  /// The 1.1.0 opacity onset, all knots and the display window remain.
  /// Version and provenance bind the complete presentation definition.
  public static var boneRevision: MedicalPresetVersion {
    get throws { try MedicalPresetVersion(major: 1, minor: 3, patch: 0) }
  }

  public static func computedTomographyBone() throws -> MedicalPresentationPreset {
    try make(
      identifier: "preset.ct.bone",
      displayName: "Bone",
      version: boneRevision,
      centre: MedicalBoneWindowLevel.defaultLevel,
      width: MedicalBoneWindowLevel.defaultWidth,
      legacyMaterial: MedicalPresetLibrary.computedTomographyBone(),
      surfaceShading: boneSurfaceShading()
    )
  }

  /// A scalar-display-only head window. No volume material is inferred: a
  /// renderer or product may compose a separately qualified material policy.
  public static func computedTomographyBrain() throws -> MedicalPresentationPreset {
    let version = try MedicalPresetVersion.version1
    let identifier = try MedicalSemanticIdentifier("preset.ct.brain")
    let centre = 40.0
    let width = 80.0
    let window = try WindowMapping(
      centre: centre,
      width: width,
      function: .linearExact
    )
    let attribution = try MedicalPresetAttribution(
      title: "Voxelia independently authored CT Brain display preset",
      author: "Raster Images India Private Ltd",
      licenceIdentifier: "MIT",
      referenceStep:
        "Apply centre 40 and width 80 as an exact linear window in calibrated Hounsfield units; do not substitute, clamp, or infer a volume material."
    )
    let provenance = try MedicalPresetProvenance(
      sourceIdentifier: MedicalSemanticIdentifier("catalogue.raster-images.ct-presentation"),
      sourceVersion: version,
      attribution: attribution
    )
    let valueRequirement = try MedicalPresetValueRequirement.computedTomographyHounsfield
    let display = try MedicalDisplayPreset(
      identifier: MedicalSemanticIdentifier("preset.ct.brain.display"),
      version: version,
      displayName: "Brain",
      intendedMeaning:
        "Calibrated-Hounsfield display window for differentiating intracranial soft-tissue attenuation.",
      modalityProfile: .computedTomographyHounsfield,
      valueRequirement: valueRequirement,
      mapping: .window(window),
      provenance: provenance,
      validationProfile: MedicalDisplayValidationProfile(
        identifier: try MedicalSemanticIdentifier("validation.preset.ct.brain.display"),
        modality: .computedTomography,
        probes: try analyticalWindowProbes(centre: centre, width: width)
      )
    )
    return try MedicalPresentationPreset(
      identifier: identifier,
      version: version,
      display: display,
      material: nil
    )
  }

  private static func make(
    identifier: String,
    displayName: String,
    version: MedicalPresetVersion? = nil,
    centre: Double,
    width: Double,
    legacyMaterial: MedicalRenderingPreset,
    surfaceShading: MedicalSurfaceShadingPolicy?
  ) throws -> MedicalPresentationPreset {
    let version = try version ?? MedicalPresetVersion.version1
    let presentationIdentifier = try MedicalSemanticIdentifier(identifier)
    let window = try WindowMapping(
      centre: centre,
      width: width,
      function: .linearExact
    )
    let provenance = try MedicalPresetProvenance(
      sourceIdentifier: MedicalSemanticIdentifier("catalogue.raster-images.ct-presentation"),
      sourceVersion: version,
      attribution: legacyMaterial.attribution
    )
    let valueRequirement = try MedicalPresetValueRequirement.computedTomographyHounsfield
    let display = try MedicalDisplayPreset(
      identifier: MedicalSemanticIdentifier("\(identifier).display"),
      version: version,
      displayName: displayName,
      intendedMeaning: legacyMaterial.intendedMeaning,
      modalityProfile: legacyMaterial.modalityProfile,
      valueRequirement: valueRequirement,
      mapping: .window(window),
      provenance: provenance,
      validationProfile: MedicalDisplayValidationProfile(
        identifier: try MedicalSemanticIdentifier("validation.\(identifier).display"),
        modality: .computedTomography,
        probes: try analyticalWindowProbes(centre: centre, width: width)
      )
    )
    let material = try MedicalVolumeMaterialPreset(
      identifier: MedicalSemanticIdentifier("\(identifier).material"),
      version: version,
      intendedMeaning: legacyMaterial.intendedMeaning,
      modalityProfile: legacyMaterial.modalityProfile,
      valueRequirement: valueRequirement,
      transferFunction: legacyMaterial.transferFunction,
      scalarBinding: .windowRelative(reference: window),
      provenance: provenance,
      validationProfile: legacyMaterial.validationProfile,
      surfaceShading: surfaceShading
    )
    return try MedicalPresentationPreset(
      identifier: presentationIdentifier,
      version: version,
      display: display,
      material: material
    )
  }

  private static func analyticalWindowProbes(
    centre: Double,
    width: Double
  ) throws -> [MedicalDisplayProbe] {
    [
      try MedicalDisplayProbe(
        label: "lower window boundary",
        calibratedScalar: centre - width / 2,
        expectedOutput: 0,
        tolerance: 1e-12
      ),
      try MedicalDisplayProbe(
        label: "window centre",
        calibratedScalar: centre,
        expectedOutput: 0.5,
        tolerance: 1e-12
      ),
      try MedicalDisplayProbe(
        label: "upper window boundary",
        calibratedScalar: centre + width / 2,
        expectedOutput: 1,
        tolerance: 1e-12
      ),
    ]
  }
}

private func append(_ version: MedicalPresetVersion, to encoder: inout CanonicalDigestEncoder) {
  encoder.append(version.major)
  encoder.append(version.minor)
  encoder.append(version.patch)
}

private func append(
  _ profile: ModalitySemanticProfile,
  to encoder: inout CanonicalDigestEncoder
) {
  encoder.append(profile.identifier.rawValue)
  encoder.append(profile.modality.rawValue)
  encoder.append(profile.scalarMeaning.rawValue)
  encoder.append(profile.isQuantitative)
  encoder.append(profile.requiresExplicitCalibration)
}

private func append(
  _ requirement: MedicalPresetValueRequirement,
  to encoder: inout CanonicalDigestEncoder
) {
  encoder.append(requirement.modality.rawValue)
  encoder.append(requirement.domainIdentity.digest)
  encoder.append(requirement.unitIdentity != nil)
  if let unitIdentity = requirement.unitIdentity { encoder.append(unitIdentity.digest) }
  encoder.append(requirement.requiresExplicitCalibration)
}

private func append(
  _ provenance: MedicalPresetProvenance,
  to encoder: inout CanonicalDigestEncoder
) {
  encoder.append(provenance.sourceIdentifier.rawValue)
  append(provenance.sourceVersion, to: &encoder)
  encoder.append(provenance.coreIdentity.digest)
}

private func append(
  _ scalarBinding: RenderMaterialScalarBinding,
  to encoder: inout CanonicalDigestEncoder
) {
  switch scalarBinding {
  case .calibratedValue:
    encoder.append(UInt8(0))
  case .windowRelative(let reference):
    encoder.append(UInt8(1))
    encoder.append(reference.contentIdentity)
  }
}

private func append(
  _ profile: MedicalValidationProfile,
  to encoder: inout CanonicalDigestEncoder
) throws {
  encoder.append(profile.identifier.rawValue)
  encoder.append(profile.modality.rawValue)
  encoder.append(UInt64(profile.probes.count))
  for probe in profile.probes {
    encoder.append(probe.label)
    try encoder.append(probe.calibratedScalar)
    try encoder.append(probe.minimumOpacity)
    try encoder.append(probe.maximumOpacity)
  }
}
