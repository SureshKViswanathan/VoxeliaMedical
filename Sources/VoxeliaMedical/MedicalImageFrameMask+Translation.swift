// SPDX-License-Identifier: MIT
import VoxeliaImaging

extension MedicalImageFrameMask {
  /// Translates authored membership in integral source-pixel cells, preserving
  /// the exact original-frame and geometry binding. Core refuses any clipping.
  /// Callers choose integral offsets from their gesture; no metric evidence is
  /// inferred and this operation grants no scalar-sampling authority.
  public func translated(columns: Int, rows: Int, geometry: MedicalImageFrameGeometry,
    maximumPixelCount: Int, maximumMaskBytes: Int) throws -> Self {
    try Task.checkCancellation()
    try require(geometry)
    let moved = try membership.translated(columns: columns, rows: rows,
      maximumPixelCount: maximumPixelCount, budget: .init(maximumBytes: maximumMaskBytes))
    try Task.checkCancellation()
    return try .init(geometry: geometry, membership: moved)
  }
}
