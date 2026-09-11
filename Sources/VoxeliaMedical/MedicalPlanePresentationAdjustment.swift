// SPDX-License-Identifier: MIT

import VoxeliaRendering

/// Explicit window/level in the presentation's calibrated input domain. Core
/// validates and executes the window; this value selects no preset or source.
public struct MedicalWindowLevel: Hashable, Sendable {
  public let centre: Double
  public let width: Double
  public let function: WindowFunction

  public init(centre: Double, width: Double, function: WindowFunction) throws {
    self.init(try WindowMapping(centre: centre, width: width, function: function))
  }

  init(_ window: WindowMapping) {
    centre = window.centre
    width = window.width
    function = window.function
  }
}

/// Already-interpreted output behavior for an explicit window. A lookup consumes
/// normalized window output; the semantic/input owner supplies its domain.
/// No source window or LUT classification is required to retain this stage.
public enum MedicalPlaneOutputStyle: Hashable, Sendable {
  case polarity(PresentationPolarity)
  case lookupTable(ScalarLookupDisplayMapping)

  func pipeline(windowLevel: MedicalWindowLevel) throws -> ScalarDisplayPipeline {
    let polarity: PresentationPolarity
    let post: ScalarLookupDisplayMapping?
    switch self {
    case .polarity(let value): (polarity, post) = (value, nil)
    case .lookupTable(let value): (polarity, post) = (.lowValuesDark, value)
    }
    return try ScalarDisplayPipeline(
      mapping: .window(
        WindowMapping(
          centre: windowLevel.centre, width: windowLevel.width, function: windowLevel.function,
          polarity: polarity)), postLookup: post)
  }
}

/// A change relative to an immutable source or Medical alternative. Identity
/// restores that alternative. No source interpretation, pixel conversion,
/// active state, sampling policy or display calibration is introduced.
public struct MedicalPlanePresentationAdjustment: Hashable, Sendable {
  public static let identity = Self(windowLevel: nil, isInverted: false)
  public let windowLevel: MedicalWindowLevel?
  public let isInverted: Bool

  public init(windowLevel: MedicalWindowLevel?, isInverted: Bool) {
    self.windowLevel = windowLevel
    self.isInverted = isInverted
  }

  func applying(to original: ScalarDisplayPipeline) throws -> ScalarDisplayPipeline {
    var mapping = original.mapping
    if let windowLevel {
      let range: ScalarOutputRange
      let polarity: PresentationPolarity
      switch mapping {
      case .window(let value): (range, polarity) = (value.outputRange, value.polarity)
      case .lookupTable(let value): (range, polarity) = (value.outputRange, value.polarity)
      case .transferFunction(let value): (range, polarity) = (value.outputRange, value.polarity)
      }
      mapping = .window(
        try WindowMapping(
          centre: windowLevel.centre, width: windowLevel.width,
          function: windowLevel.function, outputRange: range, polarity: polarity))
    }
    var post = original.postLookup
    var final = original.outputMapping
    if isInverted {
      if let output = final {
        final = try Self.inverted(output)
      } else if let output = post {
        post = try ScalarLookupDisplayMapping(
          table: output.table, outputRange: output.outputRange,
          polarity: Self.inverted(output.polarity))
      } else {
        mapping = try Self.inverted(mapping)
      }
    }
    return try ScalarDisplayPipeline(mapping: mapping, postLookup: post, outputMapping: final)
  }

  private static func inverted(_ polarity: PresentationPolarity) -> PresentationPolarity {
    polarity == .lowValuesDark ? .lowValuesBright : .lowValuesDark
  }

  private static func inverted(_ mapping: ScalarDisplayMapping) throws -> ScalarDisplayMapping {
    switch mapping {
    case .window(let value):
      return .window(
        try WindowMapping(
          centre: value.centre, width: value.width, function: value.function,
          outputRange: value.outputRange, polarity: inverted(value.polarity)))
    case .lookupTable(let value):
      return .lookupTable(
        try ScalarLookupDisplayMapping(
          table: value.table, outputRange: value.outputRange,
          polarity: inverted(value.polarity)))
    case .transferFunction(let value):
      return .transferFunction(
        try ScalarTransferFunction(
          controlPoints: value.controlPoints,
          outputRange: value.outputRange, polarity: inverted(value.polarity)))
    }
  }
}
