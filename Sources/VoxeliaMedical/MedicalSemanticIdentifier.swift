// SPDX-License-Identifier: MIT

public struct MedicalSemanticIdentifier: Hashable, Sendable, CustomStringConvertible {
  public let rawValue: String

  public init(_ rawValue: String) throws {
    let bytes = Array(rawValue.utf8)
    let allowed = bytes.allSatisfy {
      (97...122).contains($0) || (48...57).contains($0) || $0 == 45 || $0 == 46
    }
    guard (3...96).contains(bytes.count),
      let first = bytes.first,
      (97...122).contains(first),
      !rawValue.hasSuffix("."),
      !rawValue.contains(".."),
      allowed
    else {
      throw MedicalContractError.invalidText(field: .identifier)
    }
    self.rawValue = rawValue
  }

  public var description: String { rawValue }
}
