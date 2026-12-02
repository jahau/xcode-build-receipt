import XCTest
@testable import ReceiptSample

final class SampleTests: XCTestCase {
    func testAddPasses() {
        XCTAssertEqual(add(2, 3), 5)
    }

    func testDeliberateFailure() {
        XCTAssertEqual(add(2, 2), 5, "deliberate failure for the integration test")
    }

    func testSkipped() throws {
        throw XCTSkip("deliberately skipped")
    }

    func testExpectedFailure() {
        XCTExpectFailure("deliberate expected failure") {
            XCTAssertEqual(add(1, 1), 3)
        }
    }
}
