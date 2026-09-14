// SPDX-License-Identifier: MIT

import Testing
@testable import VoxeliaMedical

@Suite("Parametric display policy")
struct MedicalParametricPaletteTests {
  @Test func catalogAdmission() {
    #expect(MedicalParametricPalette.cividis.assessment.isAdmitted)
    #expect(MedicalParametricPalette.hot.assessment.isAdmitted)
    #expect(MedicalParametricPalette.jet.assessment.findings == ["H-B1", "H-B2"])
    for palette in MedicalParametricPalette.allCases {
      #expect(palette.colorEncoding == .iecSRGB)
      #expect(palette.licenseIdentifier == "MIT")
      #expect(palette.definitionVersion == "1.0.0")
      #expect(!palette.attribution.isEmpty)
    }
  }

  @Test func independentPolicyWitnesses() {
    typealias Stop = MedicalParametricColorStop
    let assess = MedicalParametricPalette.assess
    #expect(assess([Stop(0, [0, 0, 0, 0]), Stop(1, [1, 1, 1, 1])]).isAdmitted)
    #expect(assess([Stop(0, [0, 0, 0, 0.1]), Stop(1, [1, 1, 1, 1])]).findings == ["H-A1"])
    #expect(assess([
      Stop(0, [0, 0, 0, 0]), Stop(0.5, [0.5, 0.5, 0.5, 1]),
      Stop(1, [1, 1, 1, 0.5]),
    ]).findings == ["H-A2"])
    #expect(assess([Stop(0, [1, 1, 1, 0]), Stop(1, [0, 0, 0, 1])]).findings == ["H-B1", "H-B2"])
    #expect(assess([Stop(0, [0, 0, 0, 0]), Stop(1, [0, 0, 0, 1])]).findings == ["H-B1", "H-B2"])
  }

  @Test func malformedDefinitionsRefused() {
    typealias Stop = MedicalParametricColorStop
    let valid = [Stop(0, [0, 0, 0, 0]), Stop(1, [1, 1, 1, 1])]
    let fixtures: [[Stop]] = [
      [], [valid[0]], [valid[1], valid[0]], [valid[0], valid[0], valid[1]],
      [Stop(0.1, [0, 0, 0, 0]), valid[1]],
      [valid[0], Stop(1, [Double.nan, 1, 1, 1])],
      [valid[0], Stop(1, [1, 1, 1, Double.infinity])],
      [valid[0], Stop(1, [1.01, 1, 1, 1])],
    ]
    for stops in fixtures {
      #expect(MedicalParametricPalette.assess(stops).findings == ["invalid-definition"])
    }
  }
}
