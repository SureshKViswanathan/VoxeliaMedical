// SPDX-License-Identifier: MIT

import XCTest
@testable import VoxeliaMedical

final class PH00CompileMarkerTests: XCTestCase {
    func testMarkerIsInternalGovernanceOnly() {
        XCTAssertEqual(PH00CompileMarker.spdxIdentifier, "SPDX-License-Identifier: MIT")
        XCTAssertEqual(PH00CompileMarker.phase, "PH-00")
        XCTAssertEqual(PH00CompileMarker.capabilityState, "none")
    }
}
