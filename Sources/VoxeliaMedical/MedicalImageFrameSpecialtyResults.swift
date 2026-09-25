// SPDX-License-Identifier: MIT
import VoxeliaCore
import VoxeliaSpatial

/// Two interpretations of the same source-bound unoriented line angle.
public struct MedicalImageFrameDynamicAngle: Hashable, Sendable {
  public let primary: MedicalImagePlaneMeasurement
  public let reflex: MedicalImagePlaneMeasurement
}

/// A construction guide, intentionally carrying no scalar medical measurement.
public struct MedicalImageFrameAxisGuide: Hashable, Sendable {
  public let firstStart: MedicalImageFrameLocation
  public let firstEnd: MedicalImageFrameLocation
  public let secondStart: MedicalImageFrameLocation
  public let secondEnd: MedicalImageFrameLocation
}

/// Perpendicular feet are derived coordinates on the infinite baseline. They
/// may lie outside image support and grant no source-sampling authority.
public struct MedicalImageFramePerpendicularLines: Hashable, Sendable {
  public let sourceFrameIdentity: VoxeliaDigest
  public let geometryIdentity: VoxeliaDigest
  public let firstFoot: FinitePoint2D
  public let secondFoot: FinitePoint2D
  public let mainLine: MedicalImagePlaneMeasurement
  public let firstArm: MedicalImagePlaneMeasurement
  public let secondArm: MedicalImagePlaneMeasurement
  public let betweenFeet: MedicalImagePlaneMeasurement
}
