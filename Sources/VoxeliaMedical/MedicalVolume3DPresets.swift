// SPDX-License-Identifier: MIT

import Foundation
import VoxeliaCore
import VoxeliaRendering

/// Clinical 3D Volume Rendering preset groups.
public enum MedicalVolume3DPresetGroup: String, CaseIterable, Hashable, Sendable {
  case boneAndSkin = "Bone & Skin"
  case angio = "Angio"
  case organs = "Organs"
  case endoscopy = "Endoscopy"
  case vessels = "Vessels"
  case softTissue = "Soft Tissue"
}

/// Clinical 2D/3D Color Lookup Table (CLUT) definitions.
public enum MedicalColorPalette: String, CaseIterable, Hashable, Sendable {
  case grayscale = "No CLUT"
  case rainbow = "Rainbow"
  case hotIron = "Hot Iron"
  case pet = "PET"
  case ge = "GE"
  case hotGreen = "Hot Green"
  case perfusion = "Perfusion"
  case endoscopy = "Endoscopy"
  case bone = "Bone"
  case cardiac = "Cardiac"
  case spectrum = "Spectrum"
  case coolWarm = "Cool-Warm"

  public var displayName: String { rawValue }

  /// Evaluates normalized `[0, 1]` scalar into linear sRGB `(r, g, b)` components.
  public func evaluateRGB(at normalizedScalar: Double) -> SIMD3<Double> {
    let t = min(max(normalizedScalar, 0.0), 1.0)
    switch self {
    case .grayscale:
      return SIMD3(t, t, t)
    case .hotIron:
      let r = min(max(t * 3.0, 0.0), 1.0)
      let g = min(max((t - 1.0 / 3.0) * 3.0, 0.0), 1.0)
      let b = min(max((t - 2.0 / 3.0) * 3.0, 0.0), 1.0)
      return SIMD3(r, g, b)
    case .rainbow, .spectrum:
      let r = min(max((t - 0.5) * 4.0, 0.0), 1.0)
      let g = t < 0.25 ? t * 4.0 : (t <= 0.75 ? 1.0 : max(0.0, (1.0 - t) * 4.0))
      let b = t <= 0.25 ? 1.0 : max(0.0, (0.5 - t) * 4.0)
      return SIMD3(r, g, b)
    case .pet:
      let r = min(max((t - 0.35) * 2.0, 0.0), 1.0)
      let g = min(max((t - 0.65) * 2.8, 0.0), 1.0)
      let b = t < 0.5 ? t * 1.8 : max(0.0, 1.0 - (t - 0.5) * 1.5)
      return SIMD3(min(r, 1.0), min(g, 1.0), min(b, 1.0))
    case .ge:
      let r = min(max((t - 0.25) * 1.6, 0.0), 1.0)
      let g = sin(t * .pi)
      let b = min(max(1.0 - t * 1.4, 0.0), 1.0)
      return SIMD3(r, max(0.0, g), b)
    case .hotGreen:
      let r = min(max((t - 0.6) * 2.5, 0.0), 1.0)
      let g = min(max(t * 1.6, 0.0), 1.0)
      let b = min(max((t - 0.8) * 5.0, 0.0), 1.0)
      return SIMD3(r, g, b)
    case .perfusion:
      let r = min(max((t - 0.4) * 1.8, 0.0), 1.0)
      let g = min(max(1.0 - abs(t - 0.55) * 2.4, 0.0), 1.0)
      let b = min(max(1.0 - t * 1.6, 0.0), 1.0)
      return SIMD3(r, g, b)
    case .endoscopy:
      return SIMD3(
        min(1.0, t * 1.15),
        min(1.0, t * 0.78),
        min(1.0, t * 0.66)
      )
    case .bone:
      return SIMD3(
        min(1.0, t * 1.06),
        min(1.0, t * 0.98),
        min(1.0, t * 0.82)
      )
    case .cardiac:
      return SIMD3(
        min(1.0, t * 1.25),
        min(1.0, max(0.0, (t - 0.2) * 1.1)),
        min(1.0, max(0.0, (t - 0.5) * 1.4))
      )
    case .coolWarm:
      let r = 0.18 + 0.82 * t
      let g = 0.32 + 0.48 * (1.0 - abs(2.0 * t - 1.0))
      let b = 0.95 - 0.77 * t
      return SIMD3(r, g, b)
    }
  }

  /// Composes a `ScalarPlaneRGBMapping` after a normalized `ScalarDisplayPipeline`, or `nil` for grayscale.
  public func planeRGBMapping(after pipeline: ScalarDisplayPipeline) throws -> ScalarPlaneRGBMapping? {
    guard self != .grayscale else { return nil }
    guard pipeline.outputRange == .normalized else {
      throw MedicalPlanePresentationRefusal.normalizedPresentationOutputRequired
    }
    guard pipeline.outputMapping == nil else {
      throw MedicalPlaneColorPaletteRefusal.responseCompositionUnavailable
    }
    let samplePoints: [Double] = [0.0, 0.25, 0.5, 0.75, 1.0]
    let rPoints = samplePoints.map { ScalarTransferControlPoint(scalar: $0, output: evaluateRGB(at: $0).x) }
    let gPoints = samplePoints.map { ScalarTransferControlPoint(scalar: $0, output: evaluateRGB(at: $0).y) }
    let bPoints = samplePoints.map { ScalarTransferControlPoint(scalar: $0, output: evaluateRGB(at: $0).z) }
    func channel(_ pts: [ScalarTransferControlPoint]) throws -> ScalarDisplayPipeline {
      try ScalarDisplayPipeline(
        mapping: pipeline.mapping,
        postLookup: pipeline.postLookup,
        outputMapping: .transferFunction(.init(controlPoints: pts, outputRange: .normalized))
      )
    }
    return try ScalarPlaneRGBMapping(
      red: channel(rPoints),
      green: channel(gPoints),
      blue: channel(bPoints)
    )
  }
}

/// Interactive 16-bit CLUT & Opacity curve control point (`scalar` in HU or modality units).
public struct Medical16BitTransferKnot: Hashable, Sendable {
  public var scalar: Double
  public var red: Double
  public var green: Double
  public var blue: Double
  public var opacity: Double

  public init(
    scalar: Double,
    red: Double,
    green: Double,
    blue: Double,
    opacity: Double
  ) {
    self.scalar = scalar
    self.red = min(max(red, 0.0), 1.0)
    self.green = min(max(green, 0.0), 1.0)
    self.blue = min(max(blue, 0.0), 1.0)
    self.opacity = min(max(opacity, 0.0), 1.0)
  }
}

/// Interactive 16-bit CLUT + Opacity editor model for 3D Volume Rendering.
public struct Medical16BitTransferCurve: Hashable, Sendable {
  public private(set) var knots: [Medical16BitTransferKnot]

  public init(knots: [Medical16BitTransferKnot]) throws {
    let sorted = knots.sorted { $0.scalar < $1.scalar }
    guard sorted.count >= 2 else {
      throw MedicalContractError.emptyPresetCatalog
    }
    self.knots = sorted
  }

  public mutating func upsertKnot(_ knot: Medical16BitTransferKnot, mergeDistance: Double = 1.0) {
    if let existingIndex = knots.firstIndex(where: { abs($0.scalar - knot.scalar) <= mergeDistance }) {
      knots[existingIndex] = knot
    } else {
      knots.append(knot)
      knots.sort { $0.scalar < $1.scalar }
    }
  }

  public mutating func removeKnot(at index: Int) -> Bool {
    guard knots.count > 2, knots.indices.contains(index) else { return false }
    knots.remove(at: index)
    return true
  }

  public mutating func shiftWindow(deltaLevel: Double, scaleWidth: Double = 1.0) {
    guard let first = knots.first?.scalar, let last = knots.last?.scalar else { return }
    let center = 0.5 * (first + last)
    let clampedScale = max(scaleWidth, 0.05)
    for i in knots.indices {
      let offset = (knots[i].scalar - center) * clampedScale
      knots[i].scalar = center + offset + deltaLevel
    }
    // Ensure strictly increasing scalars
    for i in 1..<knots.count {
      if knots[i].scalar <= knots[i - 1].scalar {
        knots[i].scalar = knots[i - 1].scalar + 0.5
      }
    }
  }

  public func makeRenderTransferFunction() throws -> RenderTransferFunction {
    var deduped: [RenderTransferControlPoint] = []
    deduped.reserveCapacity(knots.count)
    var lastScalar = -Double.greatestFiniteMagnitude
    for knot in knots {
      let nextScalar = knot.scalar > lastScalar ? knot.scalar : lastScalar + 0.01
      lastScalar = nextScalar
      let rgba = try RenderLinearRGBA(
        red: knot.red,
        green: knot.green,
        blue: knot.blue,
        opacity: knot.opacity
      )
      deduped.append(RenderTransferControlPoint(scalar: nextScalar, value: rgba))
    }
    return try RenderTransferFunction(controlPoints: deduped)
  }
}

/// Complete 3D Volume Rendering preset definition (transfer function + lighting + WL + group).
public struct MedicalVolume3DPreset: Hashable, Sendable {
  public let identifier: String
  public let name: String
  public let group: MedicalVolume3DPresetGroup
  public let windowCenter: Double
  public let windowWidth: Double
  public let lighting: BlinnPhongLightingConfiguration
  public let curve: Medical16BitTransferCurve
  public let transferFunction: RenderTransferFunction

  public init(
    identifier: String,
    name: String,
    group: MedicalVolume3DPresetGroup,
    windowCenter: Double,
    windowWidth: Double,
    lighting: BlinnPhongLightingConfiguration,
    knots: [Medical16BitTransferKnot]
  ) throws {
    self.identifier = identifier
    self.name = name
    self.group = group
    self.windowCenter = windowCenter
    self.windowWidth = max(windowWidth, 1.0)
    self.lighting = lighting
    let curve = try Medical16BitTransferCurve(knots: knots)
    self.curve = curve
    self.transferFunction = try curve.makeRenderTransferFunction()
  }
}

/// Catalogue of 29 clinical 3D Volume Rendering presets across 6 anatomical and modality groups.
public enum MedicalVolume3DPresetCatalogue {
  public static func allPresets() throws -> [MedicalVolume3DPreset] {
    [
      // MARK: - 1. Bone & Skin (6 presets)
      try preset(
        id: "voxelia.vr.ct.bone", name: "CT - Bone", group: .boneAndSkin,
        wc: 300, ww: 1500, lighting: .bone,
        knots: [
          .init(scalar: -1024, red: 0.0, green: 0.0, blue: 0.0, opacity: 0.0),
          .init(scalar: 180, red: 0.85, green: 0.65, blue: 0.45, opacity: 0.0),
          .init(scalar: 260, red: 0.92, green: 0.78, blue: 0.58, opacity: 0.12),
          .init(scalar: 500, red: 0.96, green: 0.90, blue: 0.78, opacity: 0.55),
          .init(scalar: 1200, red: 1.0, green: 0.98, blue: 0.94, opacity: 0.95),
        ]
      ),
      try preset(
        id: "voxelia.vr.ct.glossy-bone", name: "CT - Glossy Bone", group: .boneAndSkin,
        wc: 350, ww: 1600, lighting: .glossy,
        knots: [
          .init(scalar: -1024, red: 0.0, green: 0.0, blue: 0.0, opacity: 0.0),
          .init(scalar: 200, red: 0.90, green: 0.75, blue: 0.55, opacity: 0.0),
          .init(scalar: 320, red: 0.95, green: 0.86, blue: 0.70, opacity: 0.25),
          .init(scalar: 800, red: 1.0, green: 0.97, blue: 0.90, opacity: 0.88),
          .init(scalar: 1600, red: 1.0, green: 1.0, blue: 1.0, opacity: 1.0),
        ]
      ),
      try preset(
        id: "voxelia.vr.ct.golden-bone", name: "CT - Golden Bone", group: .boneAndSkin,
        wc: 300, ww: 1400, lighting: .standard,
        knots: [
          .init(scalar: -1024, red: 0.0, green: 0.0, blue: 0.0, opacity: 0.0),
          .init(scalar: 170, red: 0.78, green: 0.52, blue: 0.22, opacity: 0.0),
          .init(scalar: 280, red: 0.92, green: 0.72, blue: 0.34, opacity: 0.20),
          .init(scalar: 650, red: 1.0, green: 0.88, blue: 0.52, opacity: 0.72),
          .init(scalar: 1400, red: 1.0, green: 0.96, blue: 0.82, opacity: 0.96),
        ]
      ),
      try preset(
        id: "voxelia.vr.ct.dental", name: "CT - Dental", group: .boneAndSkin,
        wc: 600, ww: 2400, lighting: .glossy,
        knots: [
          .init(scalar: -1024, red: 0.0, green: 0.0, blue: 0.0, opacity: 0.0),
          .init(scalar: 300, red: 0.88, green: 0.76, blue: 0.62, opacity: 0.0),
          .init(scalar: 550, red: 0.95, green: 0.88, blue: 0.78, opacity: 0.30),
          .init(scalar: 1200, red: 1.0, green: 0.98, blue: 0.94, opacity: 0.85),
          .init(scalar: 2500, red: 1.0, green: 1.0, blue: 1.0, opacity: 1.0),
        ]
      ),
      try preset(
        id: "voxelia.vr.ct.skin", name: "CT - Skin", group: .boneAndSkin,
        wc: -200, ww: 1000, lighting: .standard,
        knots: [
          .init(scalar: -1024, red: 0.92, green: 0.74, blue: 0.62, opacity: 0.0),
          .init(scalar: -650, red: 0.92, green: 0.74, blue: 0.62, opacity: 0.0),
          .init(scalar: -450, red: 0.94, green: 0.76, blue: 0.64, opacity: 0.45),
          .init(scalar: -100, red: 0.96, green: 0.80, blue: 0.68, opacity: 0.85),
          .init(scalar: 1000, red: 0.98, green: 0.86, blue: 0.76, opacity: 0.95),
        ]
      ),
      try preset(
        id: "voxelia.vr.ct.muscles-bones", name: "CT - Muscles & Bones", group: .boneAndSkin,
        wc: 200, ww: 1200, lighting: .standard,
        knots: [
          .init(scalar: -1024, red: 0.0, green: 0.0, blue: 0.0, opacity: 0.0),
          .init(scalar: -40, red: 0.75, green: 0.22, blue: 0.18, opacity: 0.0),
          .init(scalar: 45, red: 0.85, green: 0.32, blue: 0.24, opacity: 0.14),
          .init(scalar: 160, red: 0.90, green: 0.55, blue: 0.38, opacity: 0.22),
          .init(scalar: 300, red: 0.96, green: 0.86, blue: 0.72, opacity: 0.58),
          .init(scalar: 1100, red: 1.0, green: 0.98, blue: 0.92, opacity: 0.96),
        ]
      ),

      // MARK: - 2. Angio (6 presets)
      try preset(
        id: "voxelia.vr.ct.coronary", name: "CT - Coronary", group: .angio,
        wc: 250, ww: 700, lighting: .glossy,
        knots: [
          .init(scalar: -1024, red: 0.0, green: 0.0, blue: 0.0, opacity: 0.0),
          .init(scalar: 80, red: 0.75, green: 0.12, blue: 0.10, opacity: 0.0),
          .init(scalar: 160, red: 0.92, green: 0.25, blue: 0.18, opacity: 0.22),
          .init(scalar: 320, red: 1.0, green: 0.72, blue: 0.35, opacity: 0.68),
          .init(scalar: 700, red: 1.0, green: 0.96, blue: 0.88, opacity: 0.95),
        ]
      ),
      try preset(
        id: "voxelia.vr.ct.runoff", name: "CT - RunOff", group: .angio,
        wc: 280, ww: 800, lighting: .standard,
        knots: [
          .init(scalar: -1024, red: 0.0, green: 0.0, blue: 0.0, opacity: 0.0),
          .init(scalar: 110, red: 0.82, green: 0.15, blue: 0.12, opacity: 0.0),
          .init(scalar: 190, red: 0.95, green: 0.35, blue: 0.22, opacity: 0.28),
          .init(scalar: 400, red: 1.0, green: 0.82, blue: 0.55, opacity: 0.75),
          .init(scalar: 900, red: 1.0, green: 0.98, blue: 0.92, opacity: 0.96),
        ]
      ),
      try preset(
        id: "voxelia.vr.ct.angiography", name: "CT - Angiography", group: .angio,
        wc: 260, ww: 750, lighting: .glossy,
        knots: [
          .init(scalar: -1024, red: 0.0, green: 0.0, blue: 0.0, opacity: 0.0),
          .init(scalar: 100, red: 0.80, green: 0.14, blue: 0.10, opacity: 0.0),
          .init(scalar: 180, red: 0.95, green: 0.30, blue: 0.18, opacity: 0.25),
          .init(scalar: 350, red: 1.0, green: 0.78, blue: 0.42, opacity: 0.72),
          .init(scalar: 800, red: 1.0, green: 0.96, blue: 0.90, opacity: 0.95),
        ]
      ),
      try preset(
        id: "voxelia.vr.ct.aorta", name: "CT - Aorta", group: .angio,
        wc: 240, ww: 650, lighting: .standard,
        knots: [
          .init(scalar: -1024, red: 0.0, green: 0.0, blue: 0.0, opacity: 0.0),
          .init(scalar: 90, red: 0.78, green: 0.12, blue: 0.10, opacity: 0.0),
          .init(scalar: 170, red: 0.94, green: 0.28, blue: 0.18, opacity: 0.30),
          .init(scalar: 340, red: 1.0, green: 0.75, blue: 0.40, opacity: 0.78),
          .init(scalar: 750, red: 1.0, green: 0.95, blue: 0.88, opacity: 0.95),
        ]
      ),
      try preset(
        id: "voxelia.vr.ct.neuro-vessels", name: "CT - Neuro Vessels", group: .angio,
        wc: 220, ww: 600, lighting: .glossy,
        knots: [
          .init(scalar: -1024, red: 0.0, green: 0.0, blue: 0.0, opacity: 0.0),
          .init(scalar: 85, red: 0.82, green: 0.12, blue: 0.12, opacity: 0.0),
          .init(scalar: 150, red: 0.96, green: 0.28, blue: 0.20, opacity: 0.28),
          .init(scalar: 310, red: 1.0, green: 0.76, blue: 0.45, opacity: 0.74),
          .init(scalar: 700, red: 1.0, green: 0.96, blue: 0.90, opacity: 0.96),
        ]
      ),
      try preset(
        id: "voxelia.vr.mr.angio", name: "MR - Angio", group: .angio,
        wc: 400, ww: 800, lighting: .glossy,
        knots: [
          .init(scalar: 0, red: 0.0, green: 0.0, blue: 0.0, opacity: 0.0),
          .init(scalar: 120, red: 0.80, green: 0.15, blue: 0.12, opacity: 0.0),
          .init(scalar: 250, red: 0.95, green: 0.38, blue: 0.22, opacity: 0.30),
          .init(scalar: 500, red: 1.0, green: 0.82, blue: 0.50, opacity: 0.78),
          .init(scalar: 1000, red: 1.0, green: 0.98, blue: 0.92, opacity: 0.96),
        ]
      ),

      // MARK: - 3. Organs (6 presets)
      try preset(
        id: "voxelia.vr.ct.lung", name: "CT - Lung", group: .organs,
        wc: -600, ww: 1500, lighting: .matte,
        knots: [
          .init(scalar: -1024, red: 0.50, green: 0.72, blue: 0.95, opacity: 0.0),
          .init(scalar: -920, red: 0.55, green: 0.76, blue: 0.98, opacity: 0.03),
          .init(scalar: -700, red: 0.70, green: 0.86, blue: 1.0, opacity: 0.14),
          .init(scalar: -450, red: 0.84, green: 0.92, blue: 1.0, opacity: 0.04),
          .init(scalar: -150, red: 0.90, green: 0.94, blue: 1.0, opacity: 0.0),
          .init(scalar: 1000, red: 1.0, green: 1.0, blue: 1.0, opacity: 0.0),
        ]
      ),
      try preset(
        id: "voxelia.vr.ct.airways", name: "CT - Airways", group: .organs,
        wc: -700, ww: 1000, lighting: .standard,
        knots: [
          .init(scalar: -1024, red: 0.45, green: 0.78, blue: 0.96, opacity: 0.0),
          .init(scalar: -960, red: 0.52, green: 0.82, blue: 0.98, opacity: 0.18),
          .init(scalar: -800, red: 0.68, green: 0.90, blue: 1.0, opacity: 0.35),
          .init(scalar: -550, red: 0.82, green: 0.94, blue: 1.0, opacity: 0.0),
          .init(scalar: 1000, red: 1.0, green: 1.0, blue: 1.0, opacity: 0.0),
        ]
      ),
      try preset(
        id: "voxelia.vr.ct.liver", name: "CT - Liver", group: .organs,
        wc: 80, ww: 250, lighting: .standard,
        knots: [
          .init(scalar: -1024, red: 0.0, green: 0.0, blue: 0.0, opacity: 0.0),
          .init(scalar: 10, red: 0.68, green: 0.28, blue: 0.22, opacity: 0.0),
          .init(scalar: 65, red: 0.84, green: 0.42, blue: 0.32, opacity: 0.18),
          .init(scalar: 140, red: 0.95, green: 0.65, blue: 0.48, opacity: 0.42),
          .init(scalar: 300, red: 1.0, green: 0.90, blue: 0.78, opacity: 0.75),
        ]
      ),
      try preset(
        id: "voxelia.vr.ct.kidneys", name: "CT - Kidneys", group: .organs,
        wc: 120, ww: 350, lighting: .standard,
        knots: [
          .init(scalar: -1024, red: 0.0, green: 0.0, blue: 0.0, opacity: 0.0),
          .init(scalar: 20, red: 0.76, green: 0.26, blue: 0.20, opacity: 0.0),
          .init(scalar: 90, red: 0.90, green: 0.45, blue: 0.32, opacity: 0.22),
          .init(scalar: 200, red: 0.98, green: 0.75, blue: 0.52, opacity: 0.58),
          .init(scalar: 500, red: 1.0, green: 0.94, blue: 0.86, opacity: 0.90),
        ]
      ),
      try preset(
        id: "voxelia.vr.ct.cardiac", name: "CT - Cardiac", group: .organs,
        wc: 180, ww: 550, lighting: .glossy,
        knots: [
          .init(scalar: -1024, red: 0.0, green: 0.0, blue: 0.0, opacity: 0.0),
          .init(scalar: 30, red: 0.72, green: 0.18, blue: 0.15, opacity: 0.0),
          .init(scalar: 110, red: 0.90, green: 0.32, blue: 0.24, opacity: 0.18),
          .init(scalar: 260, red: 0.98, green: 0.68, blue: 0.42, opacity: 0.56),
          .init(scalar: 600, red: 1.0, green: 0.95, blue: 0.88, opacity: 0.92),
        ]
      ),
      try preset(
        id: "voxelia.vr.ct.brain", name: "CT - Brain", group: .organs,
        wc: 40, ww: 100, lighting: .matte,
        knots: [
          .init(scalar: -1024, red: 0.0, green: 0.0, blue: 0.0, opacity: 0.0),
          .init(scalar: 10, red: 0.72, green: 0.62, blue: 0.56, opacity: 0.0),
          .init(scalar: 32, red: 0.88, green: 0.78, blue: 0.70, opacity: 0.22),
          .init(scalar: 55, red: 0.96, green: 0.88, blue: 0.82, opacity: 0.48),
          .init(scalar: 120, red: 1.0, green: 0.96, blue: 0.92, opacity: 0.85),
        ]
      ),

      // MARK: - 4. Endoscopy (4 presets)
      try preset(
        id: "voxelia.vr.ct.virtual-colonoscopy", name: "CT - Virtual Colonoscopy", group: .endoscopy,
        wc: -300, ww: 1200, lighting: .endoscopy,
        knots: [
          .init(scalar: -1024, red: 0.92, green: 0.58, blue: 0.50, opacity: 0.0),
          .init(scalar: -750, red: 0.92, green: 0.58, blue: 0.50, opacity: 0.0),
          .init(scalar: -500, red: 0.95, green: 0.66, blue: 0.58, opacity: 0.65),
          .init(scalar: -150, red: 0.98, green: 0.74, blue: 0.66, opacity: 0.95),
          .init(scalar: 1000, red: 1.0, green: 0.82, blue: 0.74, opacity: 1.0),
        ]
      ),
      try preset(
        id: "voxelia.vr.ct.virtual-bronchoscopy", name: "CT - Virtual Bronchoscopy", group: .endoscopy,
        wc: -400, ww: 1200, lighting: .endoscopy,
        knots: [
          .init(scalar: -1024, red: 0.90, green: 0.62, blue: 0.54, opacity: 0.0),
          .init(scalar: -800, red: 0.90, green: 0.62, blue: 0.54, opacity: 0.0),
          .init(scalar: -550, red: 0.94, green: 0.68, blue: 0.60, opacity: 0.68),
          .init(scalar: -200, red: 0.98, green: 0.76, blue: 0.68, opacity: 0.96),
          .init(scalar: 1000, red: 1.0, green: 0.84, blue: 0.76, opacity: 1.0),
        ]
      ),
      try preset(
        id: "voxelia.vr.ct.endoscopy-default", name: "CT - Endoscopy Default", group: .endoscopy,
        wc: -250, ww: 1000, lighting: .endoscopy,
        knots: [
          .init(scalar: -1024, red: 0.94, green: 0.64, blue: 0.56, opacity: 0.0),
          .init(scalar: -650, red: 0.94, green: 0.64, blue: 0.56, opacity: 0.0),
          .init(scalar: -400, red: 0.96, green: 0.70, blue: 0.62, opacity: 0.72),
          .init(scalar: 0, red: 0.99, green: 0.78, blue: 0.70, opacity: 0.98),
          .init(scalar: 1000, red: 1.0, green: 0.86, blue: 0.78, opacity: 1.0),
        ]
      ),
      try preset(
        id: "voxelia.vr.ct.sinus-endoscopy", name: "CT - Sinus Endoscopy", group: .endoscopy,
        wc: -200, ww: 1400, lighting: .endoscopy,
        knots: [
          .init(scalar: -1024, red: 0.92, green: 0.66, blue: 0.58, opacity: 0.0),
          .init(scalar: -600, red: 0.92, green: 0.66, blue: 0.58, opacity: 0.0),
          .init(scalar: -350, red: 0.95, green: 0.72, blue: 0.64, opacity: 0.60),
          .init(scalar: 200, red: 0.98, green: 0.88, blue: 0.76, opacity: 0.96),
          .init(scalar: 1200, red: 1.0, green: 0.96, blue: 0.90, opacity: 1.0),
        ]
      ),

      // MARK: - 5. Vessels (4 presets)
      try preset(
        id: "voxelia.vr.ct.red-vessels", name: "CT - Red Vessels", group: .vessels,
        wc: 220, ww: 600, lighting: .glossy,
        knots: [
          .init(scalar: -1024, red: 0.0, green: 0.0, blue: 0.0, opacity: 0.0),
          .init(scalar: 90, red: 0.75, green: 0.08, blue: 0.08, opacity: 0.0),
          .init(scalar: 160, red: 0.92, green: 0.16, blue: 0.14, opacity: 0.32),
          .init(scalar: 300, red: 1.0, green: 0.42, blue: 0.28, opacity: 0.76),
          .init(scalar: 700, red: 1.0, green: 0.88, blue: 0.78, opacity: 0.96),
        ]
      ),
      try preset(
        id: "voxelia.vr.ct.pulmonary-arteries", name: "CT - Pulmonary Arteries", group: .vessels,
        wc: 200, ww: 550, lighting: .glossy,
        knots: [
          .init(scalar: -1024, red: 0.0, green: 0.0, blue: 0.0, opacity: 0.0),
          .init(scalar: 75, red: 0.78, green: 0.14, blue: 0.18, opacity: 0.0),
          .init(scalar: 145, red: 0.94, green: 0.28, blue: 0.28, opacity: 0.28),
          .init(scalar: 290, red: 1.0, green: 0.68, blue: 0.48, opacity: 0.74),
          .init(scalar: 650, red: 1.0, green: 0.94, blue: 0.88, opacity: 0.95),
        ]
      ),
      try preset(
        id: "voxelia.vr.ct.carotid", name: "CT - Carotid", group: .vessels,
        wc: 250, ww: 680, lighting: .glossy,
        knots: [
          .init(scalar: -1024, red: 0.0, green: 0.0, blue: 0.0, opacity: 0.0),
          .init(scalar: 95, red: 0.80, green: 0.12, blue: 0.10, opacity: 0.0),
          .init(scalar: 175, red: 0.96, green: 0.30, blue: 0.20, opacity: 0.30),
          .init(scalar: 340, red: 1.0, green: 0.76, blue: 0.42, opacity: 0.76),
          .init(scalar: 750, red: 1.0, green: 0.96, blue: 0.90, opacity: 0.96),
        ]
      ),
      try preset(
        id: "voxelia.vr.ct.portal-vein", name: "CT - Portal Vein", group: .vessels,
        wc: 150, ww: 420, lighting: .standard,
        knots: [
          .init(scalar: -1024, red: 0.0, green: 0.0, blue: 0.0, opacity: 0.0),
          .init(scalar: 55, red: 0.68, green: 0.18, blue: 0.24, opacity: 0.0),
          .init(scalar: 115, red: 0.88, green: 0.34, blue: 0.36, opacity: 0.24),
          .init(scalar: 220, red: 0.98, green: 0.68, blue: 0.56, opacity: 0.65),
          .init(scalar: 500, red: 1.0, green: 0.94, blue: 0.88, opacity: 0.92),
        ]
      ),

      // MARK: - 6. Soft Tissue (3 presets)
      try preset(
        id: "voxelia.vr.ct.abdomen", name: "CT - Abdomen", group: .softTissue,
        wc: 60, ww: 400, lighting: .standard,
        knots: [
          .init(scalar: -1024, red: 0.0, green: 0.0, blue: 0.0, opacity: 0.0),
          .init(scalar: -80, red: 0.85, green: 0.52, blue: 0.42, opacity: 0.0),
          .init(scalar: 20, red: 0.92, green: 0.62, blue: 0.52, opacity: 0.14),
          .init(scalar: 120, red: 0.98, green: 0.78, blue: 0.66, opacity: 0.32),
          .init(scalar: 350, red: 1.0, green: 0.94, blue: 0.86, opacity: 0.78),
        ]
      ),
      try preset(
        id: "voxelia.vr.ct.mediastinum", name: "CT - Mediastinum", group: .softTissue,
        wc: 50, ww: 350, lighting: .standard,
        knots: [
          .init(scalar: -1024, red: 0.0, green: 0.0, blue: 0.0, opacity: 0.0),
          .init(scalar: -60, red: 0.82, green: 0.48, blue: 0.38, opacity: 0.0),
          .init(scalar: 35, red: 0.92, green: 0.64, blue: 0.54, opacity: 0.16),
          .init(scalar: 140, red: 0.98, green: 0.80, blue: 0.68, opacity: 0.38),
          .init(scalar: 400, red: 1.0, green: 0.95, blue: 0.88, opacity: 0.82),
        ]
      ),
      try preset(
        id: "voxelia.vr.mr.soft-tissue", name: "MR - Soft Tissue", group: .softTissue,
        wc: 300, ww: 600, lighting: .matte,
        knots: [
          .init(scalar: 0, red: 0.0, green: 0.0, blue: 0.0, opacity: 0.0),
          .init(scalar: 60, red: 0.78, green: 0.68, blue: 0.60, opacity: 0.0),
          .init(scalar: 180, red: 0.90, green: 0.82, blue: 0.74, opacity: 0.18),
          .init(scalar: 420, red: 0.98, green: 0.92, blue: 0.86, opacity: 0.55),
          .init(scalar: 900, red: 1.0, green: 0.98, blue: 0.94, opacity: 0.90),
        ]
      ),
    ]
  }

  public static func presets(in group: MedicalVolume3DPresetGroup) throws -> [MedicalVolume3DPreset] {
    try allPresets().filter { $0.group == group }
  }

  public static func preset(withIdentifier identifier: String) throws -> MedicalVolume3DPreset? {
    try allPresets().first { $0.identifier == identifier }
  }

  private static func preset(
    id: String,
    name: String,
    group: MedicalVolume3DPresetGroup,
    wc: Double,
    ww: Double,
    lighting: BlinnPhongLightingConfiguration,
    knots: [Medical16BitTransferKnot]
  ) throws -> MedicalVolume3DPreset {
    try MedicalVolume3DPreset(
      identifier: id,
      name: name,
      group: group,
      windowCenter: wc,
      windowWidth: ww,
      lighting: lighting,
      knots: knots
    )
  }
}
