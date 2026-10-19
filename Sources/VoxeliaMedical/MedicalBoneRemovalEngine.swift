// SPDX-License-Identifier: MIT

import Foundation
import VoxeliaCore
import VoxeliaGeometry
import VoxeliaImaging
import VoxeliaRendering
import VoxeliaSpatial
import VoxeliaStorage

/// Result of CT Bone Removal for 3D Volume Rendering and 3D MIP.
public struct MedicalBoneRemovalResult: Hashable, Sendable {
  public let boneVoxelMask: BinaryVoxelMask
  public let visibilityMask: BinaryVoxelMask
  public let renderMasking: RenderVolumeMasking
  public let removedBoneVoxelCount: Int
}

/// Interactive and automatic CT Bone Removal engine for 3D CTA / Volume Rendering and MIP.
public enum MedicalBoneRemovalEngine {
  /// Builds a bone removal mask and `RenderVolumeMasking` by thresholding or 26-connected seed-region growing
  /// from an optional seed voxel and optional 1-voxel dilation to clear partial-volume bone rims.
  public static func computeBoneRemoval(
    in volume: NativeScalarVolume,
    minimumBoneHounsfield: Double = 220.0,
    seedVoxel: (x: Int, y: Int, z: Int)? = nil,
    dilateByOneVoxel: Bool = true
  ) throws -> MedicalBoneRemovalResult {
    let dims = volume.layout.dimensions
    let nx = dims.x
    let ny = dims.y
    let nz = dims.z
    let totalVoxels = dims.voxelCount

    var isBone = [Bool](repeating: false, count: totalVoxels)
    func flatIndex(_ x: Int, _ y: Int, _ z: Int) -> Int {
      (z * ny + y) * nx + x
    }

    if let rawSeed = seedVoxel {
      let sx = min(max(rawSeed.x, 0), nx - 1)
      let sy = min(max(rawSeed.y, 0), ny - 1)
      let sz = min(max(rawSeed.z, 0), nz - 1)
      // 6-connected fast BFS region growing from seed
      var visited = [Bool](repeating: false, count: totalVoxels)
      var queue: [(Int, Int, Int)] = [(sx, sy, sz)]
      var head = 0
      visited[flatIndex(sx, sy, sz)] = true

      let offsets = [
        (-1, 0, 0), (1, 0, 0),
        (0, -1, 0), (0, 1, 0),
        (0, 0, -1), (0, 0, 1),
      ]
      while head < queue.count {
        if head.isMultiple(of: 4096) {
          try Task.checkCancellation()
        }
        let (cx, cy, cz) = queue[head]
        head += 1
        let idx = flatIndex(cx, cy, cz)
        guard let val = try volume.calibratedIncludedValue(x: cx, y: cy, z: cz),
              val >= minimumBoneHounsfield else {
          continue
        }
        isBone[idx] = true
        for (dx, dy, dz) in offsets {
          let nxCoord = cx + dx
          let nyCoord = cy + dy
          let nzCoord = cz + dz
          guard nxCoord >= 0, nxCoord < nx,
                nyCoord >= 0, nyCoord < ny,
                nzCoord >= 0, nzCoord < nz else { continue }
          let nIdx = flatIndex(nxCoord, nyCoord, nzCoord)
          if !visited[nIdx] {
            visited[nIdx] = true
            queue.append((nxCoord, nyCoord, nzCoord))
          }
        }
      }
    } else {
      // Automatic whole-volume bone thresholding
      for z in 0..<nz {
        try Task.checkCancellation()
        for y in 0..<ny {
          for x in 0..<nx {
            if let val = try volume.calibratedIncludedValue(x: x, y: y, z: z),
               val >= minimumBoneHounsfield {
              isBone[flatIndex(x, y, z)] = true
            }
          }
        }
      }
    }

    if dilateByOneVoxel {
      var dilated = isBone
      for z in 0..<nz {
        for y in 0..<ny {
          for x in 0..<nx where isBone[flatIndex(x, y, z)] {
            for dz in -1...1 {
              let zz = z + dz
              guard zz >= 0 && zz < nz else { continue }
              for dy in -1...1 {
                let yy = y + dy
                guard yy >= 0 && yy < ny else { continue }
                for dx in -1...1 {
                  let xx = x + dx
                  guard xx >= 0 && xx < nx else { continue }
                  dilated[flatIndex(xx, yy, zz)] = true
                }
              }
            }
          }
        }
      }
      isBone = dilated
    }

    let packedCount = BinaryVoxelMask.packedByteCount(for: dims)
    var boneBytes = [UInt8](repeating: 0, count: packedCount)
    var visibleBytes = [UInt8](repeating: 0, count: packedCount)
    var removedCount = 0

    for i in 0..<totalVoxels {
      let byteIdx = i / 8
      let bitMask = UInt8(1) << (i % 8)
      if isBone[i] {
        boneBytes[byteIdx] |= bitMask
        removedCount += 1
      } else {
        visibleBytes[byteIdx] |= bitMask
      }
    }

    let budget = try ByteStorageBudget(maximumBytes: max(packedCount * 2, 1024))
    let boneStorage = try ImmutableByteStorage(adopting: boneBytes, budget: budget)
    let visibleStorage = try ImmutableByteStorage(adopting: visibleBytes, budget: budget)

    let boneMask = try BinaryVoxelMask(
      packedBits: boneStorage,
      geometry: volume.geometry,
      sourceIdentity: volume.sourceIdentity
    )
    let visibilityMask = try BinaryVoxelMask(
      packedBits: visibleStorage,
      geometry: volume.geometry,
      sourceIdentity: volume.sourceIdentity
    )
    let maskData = try RenderVolumeMaskData(
      masks: [visibilityMask],
      maximumMaskCount: 4,
      maximumPackedBytes: max(packedCount * 4, 4096)
    )
    let renderMasking = try RenderVolumeMasking(
      data: maskData,
      visibilityMaskIndex: 0,
      visibleOutsideMask: true,
      invertsVisibility: false,
      appearances: [],
      maximumAppearanceCount: 4
    )

    return MedicalBoneRemovalResult(
      boneVoxelMask: boneMask,
      visibilityMask: visibilityMask,
      renderMasking: renderMasking,
      removedBoneVoxelCount: removedCount
    )
  }
}

/// Result of 3D ROI volume measurement and optional iso-surface generation.
public struct MedicalROIVolumeMeasurement: Hashable, Sendable {
  public let voxelCount: Int
  public let voxelVolumeMillimetresCubed: Double
  public let totalVolumeMillimetresCubed: Double
  public let totalVolumeCentimetresCubed: Double
  public let meanScalar: Double
  public let minimumScalar: Double
  public let maximumScalar: Double
  public let standardDeviationScalar: Double
  public let surfaceMesh: VoxeliaIsoSurfaceMesh?
}

/// Computes physical 3D ROI volumes ($\text{mm}^3$ and $\text{cm}^3$), scalar statistics, and 3D surface meshes.
public enum MedicalROIVolumeCalculator {
  public static func computeVolume(
    in volume: NativeScalarVolume,
    mask: BinaryVoxelMask,
    extractMesh: Bool = false
  ) throws -> MedicalROIVolumeMeasurement {
    let dims = volume.layout.dimensions
    let spacing = volume.geometry.spacing
    let voxelMM3 = spacing.x * spacing.y * spacing.z

    var count = 0
    var sum = 0.0
    var sumSq = 0.0
    var minVal = Double.greatestFiniteMagnitude
    var maxVal = -Double.greatestFiniteMagnitude

    for z in 0..<dims.z {
      for y in 0..<dims.y {
        for x in 0..<dims.x {
          guard try mask.contains(x: x, y: y, z: z),
                let val = try volume.calibratedIncludedValue(x: x, y: y, z: z) else {
            continue
          }
          count += 1
          sum += val
          sumSq += val * val
          if val < minVal { minVal = val }
          if val > maxVal { maxVal = val }
        }
      }
    }

    let mean = count > 0 ? sum / Double(count) : 0.0
    let variance = count > 1 ? max(0.0, (sumSq / Double(count)) - (mean * mean)) : 0.0
    let sd = sqrt(variance)
    let totalMM3 = Double(count) * voxelMM3
    let totalCM3 = totalMM3 / 1000.0

    let mesh: VoxeliaIsoSurfaceMesh?
    if extractMesh && count > 0 {
      mesh = try ScalarVolumeIsoSurfaceExtractor.extract(
        from: volume,
        prescription: VoxeliaIsoSurfaceLayerPrescription(isoValue: minVal)
      )
    } else {
      mesh = nil
    }

    return MedicalROIVolumeMeasurement(
      voxelCount: count,
      voxelVolumeMillimetresCubed: voxelMM3,
      totalVolumeMillimetresCubed: totalMM3,
      totalVolumeCentimetresCubed: totalCM3,
      meanScalar: mean,
      minimumScalar: count > 0 ? minVal : 0.0,
      maximumScalar: count > 0 ? maxVal : 0.0,
      standardDeviationScalar: sd,
      surfaceMesh: mesh
    )
  }
}
