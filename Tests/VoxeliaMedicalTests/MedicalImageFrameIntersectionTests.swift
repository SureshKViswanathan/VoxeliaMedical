// SPDX-License-Identifier: MIT

import Testing
import VoxeliaCore
import VoxeliaImaging
import VoxeliaMedical
import VoxeliaSpatial
import VoxeliaStorage

@Suite("Medical source-bound frame intersection")
struct MedicalImageFrameIntersectionTests {
  private var limits: PlanarPatchIntersectionLimits {
    get throws { try .init(minimumSineAngle: 0.02, minimumSegmentLength: 1e-9, boundaryTolerance: 1e-10) }
  }

  @Test("anisotropic source and target coordinates identify the same patient positions")
  func boundedCoordinates() throws {
    let source = try geometry(id: 1, columns: 3, rows: 3, vertical: true, origin: .init(x: 1, y: 4, z: -3))
    let target = try geometry(id: 2, columns: 4, rows: 4)
    let result = try MedicalImageFrameIntersection.evaluate(source: source, target: target, limits: limits)
    guard case .segment(let line) = result.decision else { Issue.record("Missing image intersection"); return }
    #expect(line.sourceStart.pixel == (try .init(x: 0, y: 1)))
    #expect(line.sourceEnd.pixel == (try .init(x: 2, y: 1)))
    #expect(line.targetStart.pixel == (try .init(x: 0.5, y: 2)))
    #expect(line.targetEnd.pixel == (try .init(x: 2.5, y: 2)))
    #expect(try source.patientPosition(at: line.sourceStart).position == target.patientPosition(at: line.targetStart).position)
    #expect(try source.patientPosition(at: line.sourceEnd).position == target.patientPosition(at: line.targetEnd).position)
    #expect(line.sourceStart.sourceFrameIdentity == source.sourceFrameIdentity)
    #expect(line.targetEnd.geometryIdentity == target.contentIdentity)
    #expect(result.sourceGeometryIdentity == source.contentIdentity && result.targetGeometryIdentity == target.contentIdentity)
    #expect(try result == MedicalImageFrameIntersection.evaluate(source: source, target: target, limits: limits))
    let changed = try PlanarPatchIntersectionLimits(minimumSineAngle: 0.03,
      minimumSegmentLength: 1e-9, boundaryTolerance: 1e-10)
    #expect(try MedicalImageFrameIntersection.evaluate(source: source, target: target, limits: changed).contentIdentity
      != result.contentIdentity)
    #expect(throws: MedicalImageFrameRefusal.sourceMismatch) { try target.patientPosition(at: line.sourceStart) }
  }

  @Test("each missing source evidence item refuses without using display aspect")
  func incompleteEvidence() throws {
    let target = try geometry(id: 2)
    let variants: [(MedicalImageFrameGeometry, MedicalImageFrameIntersectionRefusal)] = [
      (try geometry(id: 1, spacing: false), .sourceMetricGeometryUnavailable),
      (try geometry(id: 1, patient: false), .sourcePatientGeometryUnavailable),
      (try geometry(id: 1, space: nil), .sourceCoordinateSpaceUnavailable)
    ]
    for (source, refusal) in variants {
      #expect(throws: refusal) { try MedicalImageFrameIntersection.evaluate(source: source, target: target, limits: limits) }
    }
    let source = try geometry(id: 1)
    let targetVariants: [(MedicalImageFrameGeometry, MedicalImageFrameIntersectionRefusal)] = [
      (try geometry(id: 2, spacing: false), .targetMetricGeometryUnavailable),
      (try geometry(id: 2, patient: false), .targetPatientGeometryUnavailable),
      (try geometry(id: 2, space: nil), .targetCoordinateSpaceUnavailable)
    ]
    for (target, refusal) in targetVariants {
      #expect(throws: refusal) { try MedicalImageFrameIntersection.evaluate(source: source, target: target, limits: limits) }
    }
  }

  @Test("coordinate mismatch, duplicate source and singleton bounds refuse explicitly")
  func authorityRefusals() throws {
    let source = try geometry(id: 1)
    #expect(throws: MedicalImageFrameIntersectionRefusal.duplicateFrame) {
      try MedicalImageFrameIntersection.evaluate(source: source, target: source, limits: limits)
    }
    #expect(throws: MedicalImageFrameIntersectionRefusal.coordinateSpaceMismatch) {
      try MedicalImageFrameIntersection.evaluate(source: source, target: geometry(id: 2, space: 9), limits: limits)
    }
    #expect(throws: MedicalImageFrameIntersectionRefusal.coordinateConventionMismatch) {
      try MedicalImageFrameIntersection.evaluate(source: source, target: geometry(id: 2, ras: true), limits: limits)
    }
    #expect(throws: MedicalImageFrameIntersectionRefusal.degenerateImageBounds) {
      try MedicalImageFrameIntersection.evaluate(source: source, target: geometry(id: 2, columns: 1), limits: limits)
    }
  }

  @Test("parallel and disjoint results retain both source witnesses")
  func emptyResults() throws {
    let source = try geometry(id: 1)
    let target = try geometry(id: 2)
    let parallel = try MedicalImageFrameIntersection.evaluate(source: source, target: target, limits: limits)
    #expect(parallel.decision == .parallel)
    #expect(parallel.sourceFrameIdentity == source.sourceFrameIdentity && parallel.targetFrameIdentity == target.sourceFrameIdentity)
    let outside = try geometry(id: 3, vertical: true, origin: .init(x: 0, y: 99, z: -3))
    let disjoint = try MedicalImageFrameIntersection.evaluate(source: outside, target: target, limits: limits)
    #expect(disjoint.decision == .disjoint && disjoint.sourceGeometryIdentity == outside.contentIdentity)
    #expect(disjoint.contentIdentity != parallel.contentIdentity)
  }

  private func identity(_ value: UInt8) throws -> VoxeliaOpaqueIdentity {
    VoxeliaOpaqueIdentity(domain: try VoxeliaDigestDomain("voxelia.validation.frame-intersection.v1"), canonicalPayload: [value])
  }

  private func geometry(id: UInt8, columns: Int = 3, rows: Int = 3, spacing: Bool = true,
    patient: Bool = true, space: UInt8? = 8, ras: Bool = false, vertical: Bool = false,
    origin: FinitePoint3D? = nil) throws -> MedicalImageFrameGeometry {
    let dimensions = try VolumeDimensions(x: columns, y: rows, z: 1)
    let volume = try NativeScalarVolume(
      storage: ImmutableByteStorage(copying: Array(repeating: id, count: columns * rows * 2),
        budget: .init(maximumBytes: columns * rows * 2)),
      layout: .init(dimensions: dimensions, encoding: .unsignedInteger16, components: [.scalar]),
      byteOrder: .littleEndian, significantBits: .fullWidth(for: .unsignedInteger16),
      calibration: .init(slope: 1, intercept: 0), polarity: .lowValuesDark,
      geometry: .init(dimensions: dimensions, origin: .init(x: 0, y: 0, z: 0),
        xDirection: .init(x: 1, y: 0, z: 0), yDirection: .init(x: 0, y: 1, z: 0), zDirection: .init(x: 0, y: 0, z: 1),
        spacing: .init(x: 1, y: 1, z: 1)), sourceIdentity: identity(id))
    let frame = try CartesianFrame3D(origin: origin ?? .init(x: 0, y: 0, z: 0),
      xAxis: .init(x: 1, y: 0, z: 0), yAxis: .init(x: 0, y: vertical ? 0 : 1, z: vertical ? 1 : 0),
      zAxis: .init(x: 0, y: vertical ? -1 : 0, z: vertical ? 0 : 1))
    let domain = try ScalarValueDomainDescriptor(identity: .init(opaqueIdentity: identity(20)), unit: nil, provenance: nil)
    return try MedicalImageFrameSource(
      frame: ScalarImageFrame(identity: identity(id), plane: NativeScalarPlane(field: ScalarImageField(sourceVolume: volume), zIndex: 0)),
      valuePipeline: .init(inputDomain: domain, outputDomain: domain, transform: .affine(.init(scale: 1, offset: 0))),
      displayPixelAspectRatio: 7,
      pixelSpacing: spacing ? .init(rowMillimetres: vertical ? 3 : 2,
        columnMillimetres: columns == 1 ? 0 : 2, calibration: .sourceDeclared) : nil,
      patientPlane: patient ? .init(frame: frame, convention: ras ? .rightAnteriorSuperior : .leftPosteriorSuperior) : nil,
      coordinateSpaceIdentity: space.map { try identity($0) }).geometry
  }
}
