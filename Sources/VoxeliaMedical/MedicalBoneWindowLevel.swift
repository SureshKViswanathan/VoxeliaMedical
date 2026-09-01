// SPDX-License-Identifier: MIT

import VoxeliaRendering

/// A Bone-only CT interaction-guidance value expressed in calibrated HU.
/// These Medical ranges bound this convenience interaction model; they are
/// not generic Core limits and Core does not clamp windows to a source range.
public struct MedicalBoneWindowLevel: Hashable, Sendable {
  public static let defaultLevel = 400.0
  public static let defaultWidth = 1800.0
  public static let permittedLevelRange = -1024.0...3071.0
  public static let permittedWidthRange = 2.0...4095.0

  public let level: Double
  public let width: Double

  public init(level: Double, width: Double) throws {
    guard level.isFinite, width.isFinite,
      Self.permittedLevelRange.contains(level),
      Self.permittedWidthRange.contains(width)
    else { throw MedicalContractError.invalidWindowLevel }
    self.level = level == 0 ? 0 : level
    self.width = width
  }

  public static var boneDefault: Self {
    get throws {
      try Self(level: defaultLevel, width: defaultWidth)
    }
  }

  /// Returns a new admitted value. Out-of-range interaction is refused rather
  /// than clamped, substituted, or wrapped.
  public func applying(deltaLevel: Double, deltaWidth: Double) throws -> Self {
    guard deltaLevel.isFinite, deltaWidth.isFinite else {
      throw MedicalContractError.invalidWindowLevel
    }
    return try Self(level: level + deltaLevel, width: width + deltaWidth)
  }

  /// Resolves the scalar display window separately from the optional 3D
  /// material definition.
  public func displayMapping() throws -> ScalarDisplayMapping {
    .window(
      try WindowMapping(
        centre: level,
        width: width,
        function: .linearExact
      )
    )
  }

  /// Resolves the complete immutable Core presentation mapping without owning
  /// active selection, source bytes, residency, or renderer state.
  public func presentationMapping() throws -> ScalarPresentationMapping {
    let bone = try MedicalPresentationPresetLibrary.computedTomographyBone()
    guard let material = bone.material else {
      throw MedicalPresentationContractError.missingResolvedMaterial
    }
    return try ScalarPresentationMapping(
      displayMapping: displayMapping(),
      materialMapping: material.coreMapping(),
      origin: PresentationMappingOrigin(
        classification: .userDefined,
        provenance: bone.display.provenance.coreIdentity
      ),
      fidelity: .exact
    )
  }

  /// Backward-compatible material-only facade. New composition code should
  /// retain `presentationMapping()` so the scalar window and RGBA material do
  /// not become semantically conflated.
  public func transferFunction() throws -> RenderTransferFunction {
    guard let transferFunction = try presentationMapping().resolvedMaterialTransferFunction()
    else { throw MedicalPresentationContractError.missingResolvedMaterial }
    return transferFunction
  }
}
