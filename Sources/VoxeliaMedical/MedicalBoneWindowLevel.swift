// SPDX-License-Identifier: MIT

import VoxeliaRendering

/// A Bone-only CT window/level adjustment over the validated Medical Bone
/// transfer function. Level and width are expressed in calibrated HU.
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

  /// Shifts and scales the exact Medical Bone control-point domain. The
  /// default W/L therefore reproduces the validated Bone preset byte-for-byte.
  public func transferFunction() throws -> RenderTransferFunction {
    let bone = try MedicalPresetLibrary.computedTomographyBone()
    let scale = width / Self.defaultWidth
    let transformed = try bone.transferFunction.controlPoints.map { point in
      let scalar = level + (point.scalar - Self.defaultLevel) * scale
      guard scalar.isFinite else { throw MedicalContractError.invalidWindowLevel }
      return RenderTransferControlPoint(scalar: scalar, value: point.value)
    }
    do {
      return try RenderTransferFunction(controlPoints: transformed)
    } catch {
      throw MedicalContractError.invalidWindowLevel
    }
  }
}
