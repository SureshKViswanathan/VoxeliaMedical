// SPDX-License-Identifier: MIT

#if !arch(arm64)
  #error("VoxeliaMedical supports ARM64 only.")
#endif
#if !(os(macOS) || os(iOS) || os(tvOS) || os(visionOS))
  #error("VoxeliaMedical supports only macOS, iOS, tvOS and visionOS.")
#endif

import VoxeliaCore
import VoxeliaSpatial

/// The anatomical side from which the observer looks toward the patient.
/// Lateral/anterior/posterior views keep superior up. Superior/inferior views
/// keep anterior up. No acquisition axis or active source is inferred.
public enum MedicalVolumeCameraPreset: String, CaseIterable, Hashable, Sendable {
  case anterior, posterior, left, right, superior, inferior

  public func orientation(in convention: MedicalCoordinateConvention) throws -> MedicalVolumeCameraOrientation {
    try MedicalVolumeCameraOrientation(preset: self, convention: convention)
  }
}

public enum MedicalVolumeCameraRefusal: String, Error, Sendable {
  case unsupportedCoordinateHandedness = "VOX-MED-CAM-001"
}

/// Domain policy only. The host must bind this convention to its admitted
/// source; Core owns fitting, ray geometry and execution. The current parallel
/// camera conversion accepts right-handed world-coordinate conventions. A
/// reflected voxel grid in an admitted world convention remains supported.
public struct MedicalVolumeCameraOrientation: Hashable, Sendable {
  public let preset: MedicalVolumeCameraPreset
  public let convention: MedicalCoordinateConvention
  public let columnDirection: UnitVector3D
  public let rowDirection: UnitVector3D
  public let viewDirection: UnitVector3D
  public let contentIdentity: VoxeliaDigest

  fileprivate init(preset: MedicalVolumeCameraPreset, convention: MedicalCoordinateConvention) throws {
    self.preset = preset
    self.convention = convention
    let reference: MedicalReferenceOrientation
    let reverse: Bool
    switch preset {
    case .anterior: (reference, reverse) = (.coronal, false)
    case .posterior: (reference, reverse) = (.coronal, true)
    case .left: (reference, reverse) = (.sagittal, false)
    case .right: (reference, reverse) = (.sagittal, true)
    case .inferior: (reference, reverse) = (.axial, false)
    case .superior: (reference, reverse) = (.axial, true)
    }
    let frame = try MedicalPlanePrescription.radiologicalFrame(reference,
      origin: .init(x: 0, y: 0, z: 0), convention: convention)
    let sign = reverse ? -1.0 : 1.0
    columnDirection = try frame.xAxis.vector.scaled(by: sign).normalized()
    rowDirection = frame.yAxis
    viewDirection = try frame.zAxis.vector.scaled(by: sign).normalized()
    guard try columnDirection.vector.cross(rowDirection.vector).dot(viewDirection.vector) > 0 else {
      throw MedicalVolumeCameraRefusal.unsupportedCoordinateHandedness
    }
    var encoder = CanonicalDigestEncoder(domain: try VoxeliaDigestDomain("voxelia.medical.volume-camera.v1"))
    encoder.append(preset.rawValue)
    encoder.append(convention.identifier.rawValue)
    for direction in [convention.positiveX, convention.positiveY, convention.positiveZ] {
      encoder.append(direction.rawValue)
    }
    for axis in [columnDirection, rowDirection, viewDirection] {
      try encoder.append(axis.x)
      try encoder.append(axis.y)
      try encoder.append(axis.z)
    }
    contentIdentity = encoder.finalize()
  }
}
