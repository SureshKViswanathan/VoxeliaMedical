// SPDX-License-Identifier: MIT

import VoxeliaRendering

public enum MedicalPlaneColorPaletteRefusal: String, CaseIterable, Error, Sendable {
  case responseCompositionUnavailable = "VOX-MED-CLR-001"
}

/// Versioned false-colour responses to normalized presentation output. These
/// describe display colour only: no tissue threshold, window, opacity material,
/// physical reference step, acquisition modality or calibrated display is inferred.
public enum MedicalPlaneColorPalette: String, CaseIterable, Hashable, Sendable {
  case hotIron = "hot-iron.v1"
  case spectrum = "spectrum.v1"
  case coolWarm = "cool-warm.v1"
  case bone = "bone.v1"

  public var definitionVersion: String { "1.0.0" }
  public var colorEncoding: RenderColorEncoding { .iecSRGB }
  public var licenseIdentifier: String { "MIT" }
  public var attribution: String {
    "Raster Images; independently specified from RasterOneImage MPR display-response behavior."
  }

  public var displayName: String {
    switch self {
    case .hotIron: "Hot Iron"
    case .spectrum: "Spectrum"
    case .coolWarm: "Cool–Warm"
    case .bone: "Bone"
    }
  }

  public var intendedMeaning: String {
    switch self {
    case .hotIron:
      "Black through red and yellow to white as normalized presentation output increases."
    case .spectrum:
      "Blue through cyan, green and yellow to red as normalized presentation output increases."
    case .coolWarm:
      "Cool blue through a neutral midpoint to warm red; the midpoint has no inferred clinical meaning."
    case .bone: "A warm grayscale tint; its name does not imply bone classification or a CT window."
    }
  }

  /// Source presentation and reader inversion have already produced a normalized
  /// scalar. Core evaluates each response after those stages, without rounding
  /// the scalar to an intermediate display byte.
  public func mapping(after pipeline: ScalarDisplayPipeline) throws -> ScalarPlaneRGBMapping {
    guard pipeline.outputRange == .normalized else {
      throw MedicalPlanePresentationRefusal.normalizedPresentationOutputRequired
    }
    guard pipeline.outputMapping == nil else {
      throw MedicalPlaneColorPaletteRefusal.responseCompositionUnavailable
    }
    let channels: [[ScalarTransferControlPoint]]
    switch self {
    case .hotIron:
      channels = [
        [
          .init(scalar: 0, output: 0), .init(scalar: 1.0 / 3, output: 1),
          .init(scalar: 1, output: 1),
        ],
        [
          .init(scalar: 0, output: 0), .init(scalar: 1.0 / 3, output: 0),
          .init(scalar: 2.0 / 3, output: 1), .init(scalar: 1, output: 1),
        ],
        [
          .init(scalar: 0, output: 0), .init(scalar: 2.0 / 3, output: 0),
          .init(scalar: 1, output: 1),
        ],
      ]
    case .spectrum:
      channels = [
        [
          .init(scalar: 0, output: 0), .init(scalar: 0.5, output: 0),
          .init(scalar: 0.75, output: 1), .init(scalar: 1, output: 1),
        ],
        [
          .init(scalar: 0, output: 0), .init(scalar: 0.25, output: 1),
          .init(scalar: 0.75, output: 1), .init(scalar: 1, output: 0),
        ],
        [
          .init(scalar: 0, output: 1), .init(scalar: 0.25, output: 1),
          .init(scalar: 0.5, output: 0), .init(scalar: 1, output: 0),
        ],
      ]
    case .coolWarm:
      channels = [
        [
          .init(scalar: 0, output: 0.18), .init(scalar: 0.5, output: 0.8),
          .init(scalar: 1, output: 1),
        ],
        [
          .init(scalar: 0, output: 0.32), .init(scalar: 0.5, output: 0.8),
          .init(scalar: 1, output: 0.18),
        ],
        [
          .init(scalar: 0, output: 0.95), .init(scalar: 0.5, output: 0.8),
          .init(scalar: 1, output: 0.18),
        ],
      ]
    case .bone:
      channels = [
        [
          .init(scalar: 0, output: 0), .init(scalar: 50.0 / 53, output: 1),
          .init(scalar: 1, output: 1),
        ],
        [.init(scalar: 0, output: 0), .init(scalar: 1, output: 0.98)],
        [.init(scalar: 0, output: 0), .init(scalar: 1, output: 0.82)],
      ]
    }
    func channel(_ points: [ScalarTransferControlPoint]) throws -> ScalarDisplayPipeline {
      try .init(
        mapping: pipeline.mapping, postLookup: pipeline.postLookup,
        outputMapping: .transferFunction(.init(controlPoints: points, outputRange: .normalized)))
    }
    return try .init(
      red: channel(channels[0]), green: channel(channels[1]), blue: channel(channels[2]))
  }
}
