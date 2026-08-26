// SPDX-License-Identifier: MIT

#if !arch(arm64)
#error("VoxeliaMedical supports ARM64 only.")
#endif

#if !(os(macOS) || os(iOS) || os(tvOS) || os(visionOS))
#error("VoxeliaMedical supports only macOS, iOS, tvOS and visionOS.")
#endif

enum PH00CompileMarker {
    static let spdxIdentifier = "SPDX-License-Identifier: MIT"
    static let phase = "PH-00"
    static let capabilityState = "none"
}
