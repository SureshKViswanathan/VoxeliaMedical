// SPDX-License-Identifier: MIT

import VoxeliaSpatial

extension AnatomicalDirection {
  public var abbreviation: String {
    switch self {
    case .left: "L"
    case .right: "R"
    case .anterior: "A"
    case .posterior: "P"
    case .superior: "S"
    case .inferior: "I"
    }
  }
}

/// A safe cardinal or compound anatomical direction produced from a generic
/// unit vector and an explicit patient-coordinate convention.
public struct MedicalDirectionLabel: Hashable, Sendable, CustomStringConvertible {
  public let directions: [AnatomicalDirection]

  public var isOblique: Bool { directions.count > 1 }
  public var description: String { directions.map(\.abbreviation).joined() }

  init(directions: [AnatomicalDirection]) {
    precondition(!directions.isEmpty && directions.count <= 3)
    self.directions = directions
  }
}

public struct MedicalPatientFrameInterpretation: Hashable, Sendable {
  public let xAxis: MedicalDirectionLabel
  public let yAxis: MedicalDirectionLabel
  public let zAxis: MedicalDirectionLabel
  public let convention: MedicalCoordinateConvention
}

public enum MedicalReferenceOrientation: String, CaseIterable, Hashable, Sendable {
  case axial
  case coronal
  case sagittal
}

public struct MedicalReferenceFrame: Hashable, Sendable {
  public let orientation: MedicalReferenceOrientation
  public let horizontalPositive: AnatomicalDirection
  public let verticalPositive: AnatomicalDirection
  public let normalPositive: AnatomicalDirection
  public let convention: MedicalCoordinateConvention
}

/// Medical-owned interpretation of domain-neutral spatial directions.
public enum MedicalOrientationAlgorithms {
  public static func label(
    for direction: UnitVector3D,
    convention: MedicalCoordinateConvention
  ) -> MedicalDirectionLabel {
    let components: [(magnitude: Double, axis: Int, direction: AnatomicalDirection)] = [
      (
        abs(direction.x), 0, direction.x >= 0 ? convention.positiveX : convention.positiveX.opposite
      ),
      (
        abs(direction.y), 1, direction.y >= 0 ? convention.positiveY : convention.positiveY.opposite
      ),
      (
        abs(direction.z), 2, direction.z >= 0 ? convention.positiveZ : convention.positiveZ.opposite
      ),
    ]
    let ordered = components.sorted {
      if $0.magnitude == $1.magnitude { return $0.axis < $1.axis }
      return $0.magnitude > $1.magnitude
    }
    if let first = ordered.first, abs(first.magnitude - 1) <= 1e-5 {
      return MedicalDirectionLabel(directions: [first.direction])
    }
    let significant = ordered.filter { $0.magnitude > 1e-5 }.map(\.direction)
    return MedicalDirectionLabel(directions: significant)
  }

  public static func interpretPatientFrame(
    xDirection: UnitVector3D,
    yDirection: UnitVector3D,
    zDirection: UnitVector3D,
    convention: MedicalCoordinateConvention
  ) -> MedicalPatientFrameInterpretation {
    MedicalPatientFrameInterpretation(
      xAxis: label(for: xDirection, convention: convention),
      yAxis: label(for: yDirection, convention: convention),
      zAxis: label(for: zDirection, convention: convention),
      convention: convention)
  }

  public static func referenceFrame(
    _ orientation: MedicalReferenceOrientation,
    convention: MedicalCoordinateConvention
  ) -> MedicalReferenceFrame {
    switch orientation {
    case .axial:
      MedicalReferenceFrame(
        orientation: orientation,
        horizontalPositive: convention.positiveX,
        verticalPositive: convention.positiveY,
        normalPositive: convention.positiveZ,
        convention: convention)
    case .coronal:
      MedicalReferenceFrame(
        orientation: orientation,
        horizontalPositive: convention.positiveX,
        verticalPositive: convention.positiveZ,
        normalPositive: convention.positiveY.opposite,
        convention: convention)
    case .sagittal:
      MedicalReferenceFrame(
        orientation: orientation,
        horizontalPositive: convention.positiveY,
        verticalPositive: convention.positiveZ,
        normalPositive: convention.positiveX,
        convention: convention)
    }
  }
}
