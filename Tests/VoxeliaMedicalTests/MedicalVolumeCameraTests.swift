// SPDX-License-Identifier: MIT
import Testing
import VoxeliaCore
import VoxeliaImaging
import VoxeliaRendering
import VoxeliaSpatial
@testable import VoxeliaMedical

@Suite("Anatomical volume camera policy")
struct MedicalVolumeCameraTests {
  @Test("six views preserve anatomical viewing side and up in LPS and RAS")
  func sidesAndUp() throws {
    let rows: [(MedicalVolumeCameraPreset, AnatomicalDirection, AnatomicalDirection, AnatomicalDirection)] = [
      (.anterior, .left, .inferior, .posterior), (.posterior, .right, .inferior, .anterior),
      (.left, .posterior, .inferior, .right), (.right, .anterior, .inferior, .left),
      (.inferior, .left, .posterior, .superior), (.superior, .right, .posterior, .inferior)]
    for convention in try [MedicalCoordinateConvention.leftPosteriorSuperior, .rightAnteriorSuperior] {
      for (preset, column, row, view) in rows {
        let orientation = try preset.orientation(in: convention)
        for (axis, direction) in [(orientation.columnDirection, column), (orientation.rowDirection, row),
                                  (orientation.viewDirection, view)] {
          #expect(MedicalOrientationAlgorithms.label(for: axis, convention: convention).directions == [direction])
        }
        #expect(try orientation.columnDirection.vector.cross(orientation.rowDirection.vector)
          == orientation.viewDirection.vector)
      }
    }
  }

  @Test("orientation identity binds preset and complete convention meaning")
  func identity() throws {
    let convention = try MedicalCoordinateConvention.leftPosteriorSuperior
    let first = try MedicalVolumeCameraPreset.anterior.orientation(in: convention)
    #expect(try MedicalVolumeCameraPreset.anterior.orientation(in: convention) == first)
    let values = try MedicalVolumeCameraPreset.allCases.map { try $0.orientation(in: convention).contentIdentity }
    #expect(Set(values).count == 6)
    let renamed = try MedicalCoordinateConvention(identifier: .init("coordinates.explicit-lps"),
      positiveX: .left, positiveY: .posterior, positiveZ: .superior)
    #expect(try MedicalVolumeCameraPreset.anterior.orientation(in: renamed).contentIdentity != first.contentIdentity)
    let changed = try MedicalCoordinateConvention(identifier: convention.identifier,
      positiveX: .right, positiveY: .anterior, positiveZ: .superior)
    #expect(try MedicalVolumeCameraPreset.anterior.orientation(in: changed).contentIdentity != first.contentIdentity)
  }

  @Test("world anatomy remains fixed for oblique and reflected acquisition grids")
  func obliqueSource() throws {
    let orientation = try MedicalVolumeCameraPreset.anterior.orientation(in: .leftPosteriorSuperior)
    let s = 0.5.squareRoot()
    for reflected in [false, true] {
      let geometry = try VoxelCenterGeometry(dimensions: .init(x: 3, y: 5, z: 7),
        origin: .init(x: 10, y: 20, z: 30), xDirection: .init(x: s, y: s, z: 0),
        yDirection: .init(x: -s, y: s, z: 0), zDirection: .init(x: 0, y: 0, z: reflected ? -1 : 1),
        spacing: .init(x: 1, y: 2, z: 3))
      let viewport = try RenderViewport(columns: 17, rows: 13)
      let camera = try ParallelVolumeCameraFraming(geometry: geometry, paddingFraction: 0.05).camera(
        columnDirection: orientation.columnDirection, viewDirection: orientation.viewDirection, viewport: viewport)
      #expect(camera.viewDirection == (try .init(x: 0, y: 1, z: 0)))
      #expect(camera.rowDirection == (try .init(x: 0, y: 0, z: -1)))
      #expect(camera.viewDirection != geometry.frame.yAxis)
      for x in [-0.5, 2.5] {
        for y in [-0.5, 4.5] {
          for z in [-0.5, 6.5] {
            let point = try geometry.indexToWorld.transform(FinitePoint3D(x: x, y: y, z: z))
            let offset = try camera.nearPlaneOrigin.displacement(to: point)
            let depth = try offset.dot(camera.viewDirection.vector)
            #expect(depth >= 0 && depth <= camera.depth)
            let column = try offset.dot(camera.columnDirection.vector) / camera.columnSpacing
            let row = try offset.dot(camera.rowDirection.vector) / camera.rowSpacing
            #expect(column >= -0.5 && column <= 16.5 && row >= -0.5 && row <= 12.5)
          }
        }
      }
    }
  }

  @Test("reflected world conventions refuse rather than silently reversing anatomical up")
  func reflectedWorldRefusal() throws {
    let convention = try MedicalCoordinateConvention(identifier: .init("coordinates.lpi"),
      positiveX: .left, positiveY: .posterior, positiveZ: .inferior)
    for preset in MedicalVolumeCameraPreset.allCases {
      #expect(throws: MedicalVolumeCameraRefusal.unsupportedCoordinateHandedness) {
        try preset.orientation(in: convention)
      }
    }
  }
}
