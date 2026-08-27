// SPDX-License-Identifier: MIT

public enum AnatomicalDirection: String, CaseIterable, Hashable, Sendable {
  case left
  case right
  case anterior
  case posterior
  case superior
  case inferior

  public var opposite: AnatomicalDirection {
    switch self {
    case .left: .right
    case .right: .left
    case .anterior: .posterior
    case .posterior: .anterior
    case .superior: .inferior
    case .inferior: .superior
    }
  }

  var anatomicalAxis: Int {
    switch self {
    case .left, .right: 0
    case .anterior, .posterior: 1
    case .superior, .inferior: 2
    }
  }
}

public struct MedicalCoordinateConvention: Hashable, Sendable {
  public let identifier: MedicalSemanticIdentifier
  public let positiveX: AnatomicalDirection
  public let positiveY: AnatomicalDirection
  public let positiveZ: AnatomicalDirection

  public init(
    identifier: MedicalSemanticIdentifier,
    positiveX: AnatomicalDirection,
    positiveY: AnatomicalDirection,
    positiveZ: AnatomicalDirection
  ) throws {
    let axes = Set([
      positiveX.anatomicalAxis,
      positiveY.anatomicalAxis,
      positiveZ.anatomicalAxis,
    ])
    guard axes.count == 3 else {
      throw MedicalContractError.invalidText(field: .identifier)
    }
    self.identifier = identifier
    self.positiveX = positiveX
    self.positiveY = positiveY
    self.positiveZ = positiveZ
  }

  public static var leftPosteriorSuperior: MedicalCoordinateConvention {
    get throws {
      try MedicalCoordinateConvention(
        identifier: MedicalSemanticIdentifier("coordinates.lps"),
        positiveX: .left,
        positiveY: .posterior,
        positiveZ: .superior
      )
    }
  }

  public static var rightAnteriorSuperior: MedicalCoordinateConvention {
    get throws {
      try MedicalCoordinateConvention(
        identifier: MedicalSemanticIdentifier("coordinates.ras"),
        positiveX: .right,
        positiveY: .anterior,
        positiveZ: .superior
      )
    }
  }
}
