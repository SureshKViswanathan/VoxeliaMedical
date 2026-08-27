// SPDX-License-Identifier: MIT

import VoxeliaSpatial

public enum MedicalRegistrationKind: String, CaseIterable, Hashable, Sendable {
  case rigidLandmark
  case affineLandmark
}

public struct MedicalLandmarkPair: Hashable, Sendable {
  public let moving: FinitePoint3D
  public let fixed: FinitePoint3D

  public init(moving: FinitePoint3D, fixed: FinitePoint3D) {
    self.moving = moving
    self.fixed = fixed
  }
}

public struct MedicalRegistrationAssessment: Hashable, Sendable {
  public let rootMeanSquareResidual: MedicalMeasurement
  public let maximumResidual: MedicalMeasurement
  public let landmarkCount: Int
  public let isWithinTolerance: Bool
}

public struct MedicalRegistrationSpecialisation: Hashable, Sendable {
  public let identifier: MedicalSemanticIdentifier
  public let kind: MedicalRegistrationKind
  public let minimumLandmarkCount: Int
  public let maximumRootMeanSquareResidualMM: Double
  public let maximumIndividualResidualMM: Double

  public init(
    identifier: MedicalSemanticIdentifier,
    kind: MedicalRegistrationKind,
    minimumLandmarkCount: Int,
    maximumRootMeanSquareResidualMM: Double,
    maximumIndividualResidualMM: Double
  ) throws {
    guard minimumLandmarkCount >= 3,
      maximumRootMeanSquareResidualMM.isFinite,
      maximumIndividualResidualMM.isFinite,
      maximumRootMeanSquareResidualMM > 0,
      maximumIndividualResidualMM >= maximumRootMeanSquareResidualMM
    else {
      throw MedicalContractError.invalidRegistrationThreshold
    }
    self.identifier = identifier
    self.kind = kind
    self.minimumLandmarkCount = minimumLandmarkCount
    self.maximumRootMeanSquareResidualMM = maximumRootMeanSquareResidualMM
    self.maximumIndividualResidualMM = maximumIndividualResidualMM
  }

  public func assess(
    movingToFixed transform: AffineTransform3D,
    landmarks: [MedicalLandmarkPair],
    coordinateStandardUncertainty: Double = 0
  ) throws -> MedicalRegistrationAssessment {
    guard landmarks.count >= minimumLandmarkCount else {
      throw MedicalContractError.tooFewRegistrationLandmarks(
        observed: landmarks.count,
        required: minimumLandmarkCount
      )
    }
    guard coordinateStandardUncertainty.isFinite else {
      throw MedicalContractError.nonFiniteMeasurement
    }
    guard coordinateStandardUncertainty >= 0 else {
      throw MedicalContractError.negativeUncertainty
    }

    var squaredSum = 0.0
    var maximum = 0.0
    for pair in landmarks {
      let transformed = try transform.transform(pair.moving)
      let residual = try transformed.displacement(to: pair.fixed).magnitude()
      squaredSum += residual * residual
      maximum = max(maximum, residual)
    }
    let rootMeanSquare = (squaredSum / Double(landmarks.count)).squareRoot()
    let uncertainty = (2 * coordinateStandardUncertainty * coordinateStandardUncertainty)
      .squareRoot()
    return MedicalRegistrationAssessment(
      rootMeanSquareResidual: try MedicalMeasurement(
        value: rootMeanSquare,
        standardUncertainty: uncertainty,
        unit: .millimeter
      ),
      maximumResidual: try MedicalMeasurement(
        value: maximum,
        standardUncertainty: uncertainty,
        unit: .millimeter
      ),
      landmarkCount: landmarks.count,
      isWithinTolerance: rootMeanSquare <= maximumRootMeanSquareResidualMM
        && maximum <= maximumIndividualResidualMM
    )
  }
}
