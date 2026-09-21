// SPDX-License-Identifier: MIT
import VoxeliaCore
import VoxeliaCPU
import VoxeliaExecution
import VoxeliaImaging
import VoxeliaMedical
import VoxeliaMetal
import VoxeliaRendering
import VoxeliaSpatial
import VoxeliaStorage

enum ProbeFailure: Error { case wrongPixels, missingBudgetRefusal, resourceLeak }
func identity(_ tag: UInt8) throws -> VoxeliaOpaqueIdentity {
  try .init(domain: .init("voxelia.test.fractional-render.v1"), canonicalPayload: [tag])
}
let geometry = try VoxelCenterGeometry(dimensions: .init(x: 3, y: 1, z: 1),
  origin: .init(x: 0, y: 0, z: 0), xDirection: .init(x: 1, y: 0, z: 0),
  yDirection: .init(x: 0, y: 1, z: 0), zDirection: .init(x: 0, y: 0, z: 1),
  spacing: .init(x: 1, y: 1, z: 1))
func volume(_ values: [UInt8], tag: UInt8) throws -> NativeScalarVolume {
  try .init(storage: .init(adopting: values, budget: .init(maximumBytes: 3)),
    layout: .init(dimensions: geometry.dimensions, encoding: .unsignedInteger8, components: [.scalar]),
    byteOrder: .littleEndian, significantBits: .fullWidth(for: .unsignedInteger8),
    calibration: .identity, polarity: .lowValuesDark, geometry: geometry, sourceIdentity: identity(tag))
}
let domain = try ScalarValueDomainDescriptor(identity: .init(opaqueIdentity: identity(3)), unit: nil, provenance: nil)
let source = try MedicalReformatSource(field: .init(sourceVolume: volume([11, 12, 13], tag: 1)),
  coordinateSpaceIdentity: identity(2), convention: .leftPosteriorSuperior,
  valuePipeline: .init(inputDomain: domain, outputDomain: domain, transform: .identity))
let reformat = try MedicalReformatPlan(source: source, prescription: .init(
  grid: .init(frame: geometry.frame, columns: 3, rows: 1, columnSpacing: 1, rowSpacing: 1),
  coordinateSpaceIdentity: source.coordinateSpaceIdentity, convention: source.convention),
  slab: .init(mode: .slice, thicknessMM: 0, maximumSampleSpacingMM: 1, maximumSamples: 1),
  interpolation: .nearest)
let metalExecutor = try CommandLine.arguments.contains("--metal") ? MetalVolumeExecutor() : nil
var cases = 0
for meaning in [MedicalFractionalSegmentationMeaning.probability, .occupancy] {
  for maximum: UInt16 in [100, 200] {
    for assessedBits: UInt8 in [0, 3, 7] {
      let mask = try BinaryVoxelMask(packedBits: .init(adopting: [assessedBits], budget: .init(maximumBytes: 1)),
        geometry: geometry, sourceIdentity: identity(5))
      let segment = try MedicalFractionalSegment(identifier: .init("segment.synthetic"),
        reference: .init(source: source), source: source, numerators: volume([0, 37, 100], tag: 4),
        coverage: .assessedVoxels(mask), meaning: meaning, maximum: maximum, provenanceIdentity: identity(6),
        maximumRetainedPayloadBytes: 4, maximumValidationVoxels: 3)
      let plan = try MedicalFractionalReferencePlanePlan(segment: segment, reformat: reformat,
        maximumRetainedPayloadBytes: 4)
      let request = try plan.renderRequest(mapping: .intensity(.init(mapping: .window(
        .init(centre: Double(maximum) / 2, width: Double(maximum), function: .linearExact)))),
        mappingColorEncoding: .linearSRGB, background: .init(red: 0, green: 0, blue: 0, opacity: 0),
        outputProfile: .linearPremultipliedRGBA64, outputIntent: .offscreenReadback)
      let result = try ReferenceScalarPlaneRenderer.render(request,
        budget: .init(maximumPixelCount: 3, maximumSampleCount: 6, maximumWorkingBytes: 4096))
      var channels: [Double] = []
      for offset in stride(from: 0, to: result.readback.storage.count, by: 8) {
        var bits: UInt64 = 0
        for byte in 0..<8 { bits |= UInt64(try result.readback.storage.byte(at: offset + byte)) << (8 * byte) }
        channels.append(Double(bitPattern: bits))
      }
      guard channels.count == 12 else { throw ProbeFailure.wrongPixels }
      if let metalExecutor {
        let ledger = try BoundedResourceLedger(ledgerIdentity: .init(opaqueIdentity: identity(7)),
          budget: .init(maximumResidentBytes: 16 * 1024 * 1024, allocationGranularityBytes: 16 * 1024))
        let execution = try await metalExecutor.executeScalarPlaneFloat32(request: request,
          maximumSampleCount: 6, ledger: ledger, reservationIdentity: .init(opaqueIdentity: identity(8)))
        guard case let .offscreenReadback(readback) = execution.result.output,
          readback.storage.count == result.readback.storage.count else { throw ProbeFailure.wrongPixels }
        for channel in channels.indices {
          var bits: UInt64 = 0
          for byte in 0..<8 {
            bits |= UInt64(try readback.storage.byte(at: channel * 8 + byte)) << (8 * byte)
          }
          guard abs(Double(bitPattern: bits) - channels[channel]) <= 0.000002 else {
            throw ProbeFailure.wrongPixels
          }
        }
        let resources = await ledger.snapshot()
        guard resources.residentBytes == 0, resources.activeReservationCount == 0,
          resources.cumulativeReservedBytes == resources.cumulativeReleasedBytes,
          execution.actualAllocatedBytes <= execution.accountedResourceBytes else { throw ProbeFailure.resourceLeak }
      }
      for pixel in 0..<3 {
        let assessed = assessedBits & (1 << pixel) != 0
        let expected = assessed ? Double([0, 37, 100][pixel]) / Double(maximum) : 0
        for channel in 0..<3 {
          guard abs(channels[4 * pixel + channel] - expected) < 1e-12 else { throw ProbeFailure.wrongPixels }
        }
        guard channels[4 * pixel + 3] == (assessed ? 1 : 0) else { throw ProbeFailure.wrongPixels }
      }
      do {
        _ = try ReferenceScalarPlaneRenderer.render(request,
          budget: .init(maximumPixelCount: 2, maximumSampleCount: 6, maximumWorkingBytes: 4096))
        throw ProbeFailure.missingBudgetRefusal
      } catch ScalarPlaneContractError.pixelBudgetExceeded {}
      cases += 1
    }
  }
}
print("PASS: \(cases) fractional CPU render cases; exact-value mapping, assessment alpha and pixel budgets")
if metalExecutor != nil { print("PASS: \(cases) Metal comparisons within 2e-6; reservations fully released") }
