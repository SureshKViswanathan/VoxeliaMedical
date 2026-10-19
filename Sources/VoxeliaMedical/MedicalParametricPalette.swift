// SPDX-License-Identifier: MIT

import VoxeliaRendering

/// A normalized display-response anchor, not a physical volume material.
public struct MedicalParametricColorStop: Equatable, Sendable {
  public let fraction: Double
  public let rgba: SIMD4<Double>

  init(_ fraction: Double, _ rgba: SIMD4<Double>) {
    self.fraction = fraction
    self.rgba = rgba
  }
}

/// Ordinal display checks only; passing does not establish clinical or CVD suitability.
public struct MedicalParametricPaletteAssessment: Equatable, Sendable {
  public let findings: [String]
  public var isAdmitted: Bool { findings.isEmpty }
}

/// Versioned parametric-map display definitions. Core performs interpolation and
/// compositing. The application chooses a palette and explicit scalar range.
/// Alpha describes overlay display response, with no physical reference step.
public enum MedicalParametricPalette: String, CaseIterable, Sendable {
  case cividis = "cividis.v1"
  case hot = "hot.v1"
  case jet = "jet.v1"

  public var definitionVersion: String { "1.0.0" }
  public var colorEncoding: RenderColorEncoding { .iecSRGB }
  public var licenseIdentifier: String { "MIT" }
  public var attribution: String {
    "Raster Images; normalized anchor data preserved from the historical parametric display specification."
  }
  public var displayName: String {
    switch self {
    case .cividis: "Cividis"
    case .hot: "Hot"
    case .jet: "Jet"
    }
  }

  /// Includes refused definitions for inspection; callers must check assessment
  /// before offering a definition for ordinal parametric-map presentation.
  public var stops: [MedicalParametricColorStop] {
    switch self {
    case .cividis:
      [
        .init(0, [0, 0.125, 0.298, 0]),
        .init(0.10, [0, 0.165, 0.357, 0.35]),
        .init(0.25, [0.184, 0.263, 0.404, 0.80]),
        .init(0.40, [0.361, 0.365, 0.431, 1]),
        .init(0.50, [0.486, 0.482, 0.471, 1]),
        .init(0.60, [0.612, 0.596, 0.447, 1]),
        .init(0.75, [0.792, 0.749, 0.369, 1]),
        .init(0.90, [0.941, 0.859, 0.298, 1]),
        .init(1, [1, 0.918, 0.275, 1]),
      ]
    case .hot:
      [
        .init(0, [0, 0, 0, 0]), .init(0.10, [0.4, 0, 0, 0.60]),
        .init(0.40, [1, 0, 0, 1]), .init(0.75, [1, 1, 0, 1]),
        .init(1, [1, 1, 1, 1]),
      ]
    case .jet:
      [
        .init(0, [0, 0, 0.5, 0]), .init(0.125, [0, 0, 1, 0.75]),
        .init(0.375, [0, 1, 1, 1]), .init(0.625, [1, 1, 0, 1]),
        .init(0.875, [1, 0, 0, 1]), .init(1, [0.5, 0, 0, 1]),
      ]
    }
  }

  public var assessment: MedicalParametricPaletteAssessment { Self.assess(stops) }

  /// Whether the palette has valid finite stops in `[0, 1]` suitable for clinical false-color display.
  public var isClinicalDisplayValid: Bool {
    !Self.assess(stops).findings.contains("invalid-definition")
  }

  /// Evaluate the preserved ordinal policy on encoded display components.
  /// These are deliberately not linear-light luminance or calibrated measurements.
  static func assess(_ stops: [MedicalParametricColorStop]) -> MedicalParametricPaletteAssessment {
    guard stops.count >= 2, stops.first?.fraction == 0, stops.last?.fraction == 1,
      stops.allSatisfy({ stop in
        stop.fraction.isFinite && (0...1).contains(stop.fraction)
          && (0..<4).allSatisfy { stop.rgba[$0].isFinite && (0...1).contains(stop.rgba[$0]) }
      }), zip(stops, stops.dropFirst()).allSatisfy({ $0.fraction < $1.fraction })
    else { return .init(findings: ["invalid-definition"]) }

    // Severity-one Machado response matrices retained as specification data.
    let responses: [[SIMD3<Double>]] = [
      [.init(0.367322, 0.860646, -0.227968), .init(0.280085, 0.672501, 0.047413),
       .init(-0.011820, 0.042940, 0.968881)],
      [.init(0.152286, 1.052583, -0.204868), .init(0.114503, 0.786281, 0.099216),
       .init(-0.003882, -0.048116, 1.051998)],
    ]
    func score(_ value: SIMD3<Double>) -> Double {
      value.x * 0.2126 + value.y * 0.7152 + value.z * 0.0722
    }
    func rgb(_ stop: MedicalParametricColorStop) -> SIMD3<Double> {
      .init(stop.rgba.x, stop.rgba.y, stop.rgba.z)
    }
    func projected(_ value: SIMD3<Double>, _ rows: [SIMD3<Double>]) -> Double {
      func component(_ row: SIMD3<Double>) -> Double {
        row.x * value.x + row.y * value.y + row.z * value.z
      }
      return score(.init(component(rows[0]), component(rows[1]), component(rows[2])))
    }
    let pairs = Array(zip(stops, stops.dropFirst()))
    var findings: [String] = []
    if stops[0].rgba.w > 0 { findings.append("H-A1") }
    if pairs.contains(where: { $1.rgba.w < $0.rgba.w }) { findings.append("H-A2") }
    if pairs.contains(where: { score(rgb($1)) - score(rgb($0)) < 1e-9 }) {
      findings.append("H-B1")
    }
    if responses.contains(where: { response in
      pairs.contains { projected(rgb($1), response) - projected(rgb($0), response) <= 0 }
    }) { findings.append("H-B2") }
    return .init(findings: findings)
  }
}
