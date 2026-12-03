import XCTest
@testable import ReceiptSample

final class SampleTests: XCTestCase {
    func testAddPasses() {
        XCTAssertEqual(sum(2, 3), 5)
    }

    func testDeliberateFailure() {
        XCTAssertEqual(sum(2, 2), 5, "deliberate failure for the integration test")
    }

    func testSkipped() throws {
        throw XCTSkip("deliberately skipped")
    }

    func testExpectedFailure() {
        XCTExpectFailure("deliberate expected failure") {
            XCTAssertEqual(sum(1, 1), 3)
        }
    }
}
