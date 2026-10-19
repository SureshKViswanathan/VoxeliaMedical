// SPDX-License-Identifier: MIT

import Testing
import VoxeliaCore
import VoxeliaImaging
import VoxeliaMedical
import VoxeliaRendering
import VoxeliaSpatial
import VoxeliaStorage

@Suite("VoxeliaMedical 3D Volume Extensions Tests")
struct MedicalVolume3DExtensionsTests {
  @Test("MedicalVolume3DPresetCatalogue provides all 29 clinical 3D VR presets across 6 groups")
  func validatesAll29Volume3DPresetsAndCLUTs() throws {
    let presets = try MedicalVolume3DPresetCatalogue.allPresets()
    #expect(presets.count == 29)
    for group in MedicalVolume3DPresetGroup.allCases {
      let groupPresets = try MedicalVolume3DPresetCatalogue.presets(in: group)
      #expect(!groupPresets.isEmpty)
    }

    for clut in MedicalColorPalette.allCases {
      let mid = clut.evaluateRGB(at: 0.5)
      #expect(mid.x >= 0.0 && mid.x <= 1.0)
      #expect(mid.y >= 0.0 && mid.y <= 1.0)
      #expect(mid.z >= 0.0 && mid.z <= 1.0)
    }
  }

  @Test("MedicalEndoscopySession and MedicalFlyThruTrajectory interpolate smoothly")
  func validatesEndoscopySessionAndFlyThruTrajectory() throws {
    let dims = try VolumeDimensions(x: 16, y: 16, z: 16)
    let geom = try VoxelCenterGeometry(
      dimensions: dims,
      origin: FinitePoint3D(x: 0, y: 0, z: 0),
      xDirection: UnitVector3D(x: 1, y: 0, z: 0),
      yDirection: UnitVector3D(x: 0, y: 1, z: 0),
      zDirection: UnitVector3D(x: 0, y: 0, z: 1),
      spacing: VoxelSpacing3D(x: 1.0, y: 1.0, z: 1.0),
      requiring: .rightHanded
    )
    var session = try MedicalEndoscopySession(volumeGeometry: geom)
    try session.moveCameraOrigin(to: FinitePoint3D(x: 4.0, y: 5.0, z: 6.0))
    #expect(abs(session.camera.origin.x - 4.0) < 1e-6)

    let trajectory = try MedicalFlyThruTrajectory.fromCenterline(
      points: [
        FinitePoint3D(x: 2, y: 2, z: 2),
        FinitePoint3D(x: 4, y: 4, z: 6),
        FinitePoint3D(x: 6, y: 8, z: 10),
      ]
    )
    let sampled = try trajectory.sampleFrames(count: 10)
    #expect(sampled.count == 10)
  }

  @Test("MedicalBoneRemovalEngine and MedicalROIVolumeCalculator segment bone and measure cm3")
  func validatesBoneRemovalAndROIVolumeCalculation() throws {
    let dims = try VolumeDimensions(x: 8, y: 8, z: 8)
    var bytes: [UInt8] = []
    bytes.reserveCapacity(dims.voxelCount * 2)
    for z in 0..<dims.z {
      for y in 0..<dims.y {
        for x in 0..<dims.x {
          let isBoneCenter = (2...4).contains(x) && (2...4).contains(y) && (2...4).contains(z)
          let hu: Int16 = isBoneCenter ? 600 : 40
          let u = UInt16(bitPattern: hu)
          bytes.append(UInt8(truncatingIfNeeded: u))
          bytes.append(UInt8(truncatingIfNeeded: u >> 8))
        }
      }
    }
    let storage = try ImmutableByteStorage(
      adopting: bytes,
      budget: try ByteStorageBudget(maximumBytes: bytes.count)
    )
    let layout = try ContiguousVolumeLayout(
      dimensions: dims,
      encoding: .signedInteger16,
      components: [.scalar]
    )
    let geom = try VoxelCenterGeometry(
      dimensions: dims,
      origin: FinitePoint3D(x: 0, y: 0, z: 0),
      xDirection: UnitVector3D(x: 1, y: 0, z: 0),
      yDirection: UnitVector3D(x: 0, y: 1, z: 0),
      zDirection: UnitVector3D(x: 0, y: 0, z: 1),
      spacing: VoxelSpacing3D(x: 1.0, y: 1.0, z: 2.0),
      requiring: .rightHanded
    )
    let volume = try NativeScalarVolume(
      storage: storage,
      layout: layout,
      byteOrder: .littleEndian,
      significantBits: SignificantBitLayout(bitsStored: 16, highBit: 15, allocatedBits: 16),
      calibration: LinearCalibration(slope: 1.0, intercept: 0.0),
      polarity: .lowValuesDark,
      geometry: geom,
      sourceIdentity: VoxeliaOpaqueIdentity(
        domain: VoxeliaDigestDomain("voxelia.medical.test.v1"),
        canonicalPayload: [1, 2, 3]
      )
    )

    let removal = try MedicalBoneRemovalEngine.computeBoneRemoval(
      in: volume,
      minimumBoneHounsfield: 250.0,
      seedVoxel: (3, 3, 3),
      dilateByOneVoxel: false
    )
    #expect(removal.removedBoneVoxelCount == 27)

    let roiMeasurement = try MedicalROIVolumeCalculator.computeVolume(
      in: volume,
      mask: removal.boneVoxelMask,
      extractMesh: true
    )
    #expect(roiMeasurement.voxelCount == 27)
    #expect(abs(roiMeasurement.totalVolumeMillimetresCubed - 54.0) < 1e-6)
    #expect(abs(roiMeasurement.meanScalar - 600.0) < 1e-6)
    #expect(roiMeasurement.surfaceMesh != nil)
  }
}
