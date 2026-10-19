// SPDX-License-Identifier: MIT

import Foundation
import VoxeliaCore
import VoxeliaImaging
import VoxeliaRendering
import VoxeliaSpatial

/// A keyframe on a 3D Endoscopy / 3D VR Fly-Thru trajectory.
public struct MedicalEndoscopyKeyFrame: Hashable, Sendable {
  public let identifier: UUID
  public var camera: PerspectiveRenderCamera
  public var timestampSeconds: Double
  public var label: String

  public init(
    identifier: UUID = UUID(),
    camera: PerspectiveRenderCamera,
    timestampSeconds: Double,
    label: String = ""
  ) {
    self.identifier = identifier
    self.camera = camera
    self.timestampSeconds = max(0.0, timestampSeconds)
    self.label = label
  }
}

/// Interpolated Catmull-Rom + orthonormal camera basis trajectory for `Fly Thru` movie/series export.
public struct MedicalFlyThruTrajectory: Hashable, Sendable {
  public private(set) var keyFrames: [MedicalEndoscopyKeyFrame]
  public var loopsBackToStart: Bool

  public init(
    keyFrames: [MedicalEndoscopyKeyFrame] = [],
    loopsBackToStart: Bool = false
  ) {
    self.keyFrames = keyFrames.sorted { $0.timestampSeconds < $1.timestampSeconds }
    self.loopsBackToStart = loopsBackToStart
  }

  public mutating func addKeyFrame(_ keyFrame: MedicalEndoscopyKeyFrame) {
    keyFrames.append(keyFrame)
    keyFrames.sort { $0.timestampSeconds < $1.timestampSeconds }
  }

  public mutating func removeKeyFrame(at index: Int) {
    guard keyFrames.indices.contains(index) else { return }
    keyFrames.remove(at: index)
  }

  public mutating func removeAll() {
    keyFrames.removeAll()
  }

  /// Evaluates the interpolated `PerspectiveRenderCamera` at normalized progress `t` in `[0, 1]`.
  public func camera(atNormalizedProgress t: Double) throws -> PerspectiveRenderCamera? {
    guard !keyFrames.isEmpty else { return nil }
    if keyFrames.count == 1 { return keyFrames[0].camera }

    let clampedT = min(max(t, 0.0), 1.0)
    let segmentCount = keyFrames.count - 1
    let scaled = clampedT * Double(segmentCount)
    let index = min(Int(scaled.rounded(.down)), segmentCount - 1)
    let localT = scaled - Double(index)

    let p0 = keyFrames[max(index - 1, 0)].camera
    let p1 = keyFrames[index].camera
    let p2 = keyFrames[min(index + 1, segmentCount)].camera
    let p3 = keyFrames[min(index + 2, segmentCount)].camera

    let pos = catmullRom(
      p0: p0.origin,
      p1: p1.origin,
      p2: p2.origin,
      p3: p3.origin,
      t: localT
    )

    // Linearly blend and re-orthonormalize camera frame
    let forward = lerpDirection(p1.viewDirection, p2.viewDirection, t: localT)
    let upApprox = lerpDirection(p1.rowDirection, p2.rowDirection, t: localT)
    // right = rowDirection x viewDirection for right-handed (col, row, view) frame
    let colRaw = cross(upApprox, forward)
    let colSq = colRaw.x * colRaw.x + colRaw.y * colRaw.y + colRaw.z * colRaw.z
    let colLen = sqrt(colSq)
    let colUnit: UnitVector3D
    if colLen > 1e-6 {
      colUnit = try UnitVector3D(
        x: colRaw.x / colLen,
        y: colRaw.y / colLen,
        z: colRaw.z / colLen
      )
    } else {
      colUnit = p1.columnDirection
    }
    let trueRowRaw = cross(forward, colUnit)
    let rowUnit = try UnitVector3D(
      x: trueRowRaw.x,
      y: trueRowRaw.y,
      z: trueRowRaw.z
    )

    let fov = p1.verticalFieldOfViewRadians + (p2.verticalFieldOfViewRadians - p1.verticalFieldOfViewRadians) * localT
    let near = p1.nearClipDistance + (p2.nearClipDistance - p1.nearClipDistance) * localT
    let far = p1.farClipDistance + (p2.farClipDistance - p1.farClipDistance) * localT

    return try PerspectiveRenderCamera(
      origin: pos,
      columnDirection: colUnit,
      rowDirection: rowUnit,
      viewDirection: forward,
      verticalFieldOfViewRadians: fov,
      nearClipDistance: near,
      farClipDistance: far
    )
  }

  /// Generates `frameCount` evenly spaced cameras along the Fly-Thru path.
  public func sampleFrames(count frameCount: Int) throws -> [PerspectiveRenderCamera] {
    guard frameCount > 0, !keyFrames.isEmpty else { return [] }
    if frameCount == 1 {
      return [keyFrames[0].camera]
    }
    var frames: [PerspectiveRenderCamera] = []
    frames.reserveCapacity(frameCount)
    for i in 0..<frameCount {
      let t = Double(i) / Double(frameCount - 1)
      if let cam = try camera(atNormalizedProgress: t) {
        frames.append(cam)
      }
    }
    return frames
  }

  /// Builds a `MedicalFlyThruTrajectory` automatically along a 3D vessel/lumen centerline.
  public static func fromCenterline(
    points: [FinitePoint3D],
    verticalFieldOfViewDegrees: Double = 75.0,
    farClipMillimetres: Double = 180.0
  ) throws -> MedicalFlyThruTrajectory {
    guard points.count >= 2 else {
      return MedicalFlyThruTrajectory()
    }
    let unitZ = try UnitVector3D(x: 0.0, y: 0.0, z: 1.0)
    let unitY = try UnitVector3D(x: 0.0, y: 1.0, z: 0.0)
    let fovRad = verticalFieldOfViewDegrees * .pi / 180.0

    var keyFrames: [MedicalEndoscopyKeyFrame] = []
    keyFrames.reserveCapacity(points.count)
    for i in points.indices {
      let current = points[i]
      let next = i + 1 < points.count ? points[i + 1] : points[i]
      let prev = i > 0 ? points[i - 1] : points[i]
      let dx = next.x - prev.x
      let dy = next.y - prev.y
      let dz = next.z - prev.z
      let lenSq = dx * dx + dy * dy + dz * dz
      let len = sqrt(lenSq)
      let fwd: UnitVector3D = len > 1e-6
        ? try UnitVector3D(x: dx / len, y: dy / len, z: dz / len)
        : unitZ
      let refRow: UnitVector3D = abs(fwd.z) < 0.9 ? unitZ : unitY
      let colX = refRow.y * fwd.z - refRow.z * fwd.y
      let colY = refRow.z * fwd.x - refRow.x * fwd.z
      let colZ = refRow.x * fwd.y - refRow.y * fwd.x
      let colLen = max(sqrt(colX * colX + colY * colY + colZ * colZ), 1e-6)
      let col = try UnitVector3D(x: colX / colLen, y: colY / colLen, z: colZ / colLen)

      let rowX = fwd.y * col.z - fwd.z * col.y
      let rowY = fwd.z * col.x - fwd.x * col.z
      let rowZ = fwd.x * col.y - fwd.y * col.x
      let row = try UnitVector3D(x: rowX, y: rowY, z: rowZ)

      let cam = try PerspectiveRenderCamera(
        origin: current,
        columnDirection: col,
        rowDirection: row,
        viewDirection: fwd,
        verticalFieldOfViewRadians: fovRad,
        nearClipDistance: 1.0,
        farClipDistance: farClipMillimetres
      )
      keyFrames.append(
        MedicalEndoscopyKeyFrame(
          camera: cam,
          timestampSeconds: Double(i),
          label: "Step \(i + 1)"
        )
      )
    }
    return MedicalFlyThruTrajectory(keyFrames: keyFrames)
  }

  private func catmullRom(
    p0: FinitePoint3D,
    p1: FinitePoint3D,
    p2: FinitePoint3D,
    p3: FinitePoint3D,
    t: Double
  ) -> FinitePoint3D {
    let t2 = t * t
    let t3 = t2 * t
    func interp(_ v0: Double, _ v1: Double, _ v2: Double, _ v3: Double) -> Double {
      0.5 * (
        (2.0 * v1) +
        (-v0 + v2) * t +
        (2.0 * v0 - 5.0 * v1 + 4.0 * v2 - v3) * t2 +
        (-v0 + 3.0 * v1 - 3.0 * v2 + v3) * t3
      )
    }
    let x = interp(p0.x, p1.x, p2.x, p3.x)
    let y = interp(p0.y, p1.y, p2.y, p3.y)
    let z = interp(p0.z, p1.z, p2.z, p3.z)
    return (try? FinitePoint3D(x: x, y: y, z: z)) ?? p1
  }

  private func lerpDirection(_ a: UnitVector3D, _ b: UnitVector3D, t: Double) -> UnitVector3D {
    let x = a.x + (b.x - a.x) * t
    let y = a.y + (b.y - a.y) * t
    let z = a.z + (b.z - a.z) * t
    return (try? UnitVector3D(x: x, y: y, z: z)) ?? a
  }

  private func cross(_ a: UnitVector3D, _ b: UnitVector3D) -> (x: Double, y: Double, z: Double) {
    (
      x: a.y * b.z - a.z * b.y,
      y: a.z * b.x - a.x * b.z,
      z: a.x * b.y - a.y * b.x
    )
  }
}

/// Projected 2D camera icon & FOV frustum rays on an orthogonal MPR reference plane in 3D Endoscopy.
public struct MedicalEndoscopyMPRFrustumOverlay: Hashable, Sendable {
  public let cameraPositionInPlane: FinitePoint2D
  public let lookTargetInPlane: FinitePoint2D
  public let leftFrustumEdgeInPlane: FinitePoint2D
  public let rightFrustumEdgeInPlane: FinitePoint2D
}

/// Synchronized 4-quadrant state for virtual 3D Endoscopy:
/// - Top-Left: Axial MPR at camera position
/// - Bottom-Left: Coronal MPR at camera position
/// - Top-Right: Sagittal MPR at camera position
/// - Bottom-Right: Perspective 3D Endoscopy view with interactive `PerspectiveRenderCamera` + `MedicalFlyThruTrajectory`
public struct MedicalEndoscopySession: Hashable, Sendable {
  public var camera: PerspectiveRenderCamera
  public var preset: MedicalVolume3DPreset
  public var trajectory: MedicalFlyThruTrajectory
  public var stepSizeMillimetres: Double

  public init(
    volumeGeometry: VoxelCenterGeometry,
    preset: MedicalVolume3DPreset? = nil
  ) throws {
    let dims = volumeGeometry.dimensions
    let spacing = volumeGeometry.spacing
    let origin = volumeGeometry.frame.origin
    let xAxis = volumeGeometry.frame.xAxis
    let yAxis = volumeGeometry.frame.yAxis
    let zAxis = volumeGeometry.frame.zAxis

    let halfX = 0.5 * Double(max(dims.x - 1, 0)) * spacing.x
    let halfY = 0.5 * Double(max(dims.y - 1, 0)) * spacing.y
    let halfZ = 0.5 * Double(max(dims.z - 1, 0)) * spacing.z
    let center = try FinitePoint3D(
      x: origin.x + xAxis.x * halfX + yAxis.x * halfY + zAxis.x * halfZ,
      y: origin.y + xAxis.y * halfX + yAxis.y * halfY + zAxis.y * halfZ,
      z: origin.z + xAxis.z * halfX + yAxis.z * halfY + zAxis.z * halfZ
    )

    let colDir = try UnitVector3D(x: 1.0, y: 0.0, z: 0.0)
    let rowDir = try UnitVector3D(x: 0.0, y: 1.0, z: 0.0)
    let viewDir = try UnitVector3D(x: 0.0, y: 0.0, z: 1.0)
    self.camera = try PerspectiveRenderCamera(
      origin: center,
      columnDirection: colDir,
      rowDirection: rowDir,
      viewDirection: viewDir,
      verticalFieldOfViewRadians: 75.0 * .pi / 180.0,
      nearClipDistance: 1.0,
      farClipDistance: 200.0
    )
    if let preset {
      self.preset = preset
    } else {
      self.preset = try MedicalVolume3DPresetCatalogue.preset(withIdentifier: "voxelia.vr.ct.endoscopy-default")
        ?? MedicalVolume3DPresetCatalogue.allPresets()[0]
    }
    self.trajectory = MedicalFlyThruTrajectory()
    self.stepSizeMillimetres = 2.0
  }

  /// Synchronizes the camera focal origin when the user drags the 3D camera crosshair in any of the 3 MPR panes.
  public mutating func moveCameraOrigin(to worldPoint: FinitePoint3D) throws {
    camera = try PerspectiveRenderCamera(
      origin: worldPoint,
      columnDirection: camera.columnDirection,
      rowDirection: camera.rowDirection,
      viewDirection: camera.viewDirection,
      verticalFieldOfViewRadians: camera.verticalFieldOfViewRadians,
      nearClipDistance: camera.nearClipDistance,
      farClipDistance: camera.farClipDistance
    )
  }

  /// Projects the 3D Endoscopy camera position and frustum cone onto a 2D MPR plane frame.
  public func projectFrustum(onto planeFrame: CartesianFrame3D, displayLengthMillimetres: Double = 35.0) throws -> MedicalEndoscopyMPRFrustumOverlay {
    func project(_ p: FinitePoint3D) throws -> FinitePoint2D {
      let dx = p.x - planeFrame.origin.x
      let dy = p.y - planeFrame.origin.y
      let dz = p.z - planeFrame.origin.z
      let u = dx * planeFrame.xAxis.x + dy * planeFrame.xAxis.y + dz * planeFrame.xAxis.z
      let v = dx * planeFrame.yAxis.x + dy * planeFrame.yAxis.y + dz * planeFrame.yAxis.z
      return try FinitePoint2D(x: u, y: v)
    }

    let origin = camera.origin
    let fwd = camera.viewDirection
    let right = camera.columnDirection
    let halfAngle = camera.verticalFieldOfViewRadians * 0.5
    let spread = tan(halfAngle) * displayLengthMillimetres

    let lookPt = try FinitePoint3D(
      x: origin.x + fwd.x * displayLengthMillimetres,
      y: origin.y + fwd.y * displayLengthMillimetres,
      z: origin.z + fwd.z * displayLengthMillimetres
    )
    let leftPt = try FinitePoint3D(
      x: lookPt.x - right.x * spread,
      y: lookPt.y - right.y * spread,
      z: lookPt.z - right.z * spread
    )
    let rightPt = try FinitePoint3D(
      x: lookPt.x + right.x * spread,
      y: lookPt.y + right.y * spread,
      z: lookPt.z + right.z * spread
    )

    return try MedicalEndoscopyMPRFrustumOverlay(
      cameraPositionInPlane: project(origin),
      lookTargetInPlane: project(lookPt),
      leftFrustumEdgeInPlane: project(leftPt),
      rightFrustumEdgeInPlane: project(rightPt)
    )
  }
}
