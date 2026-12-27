import CloudKit
import XCTest
@testable import MyCar

final class AccountProblemTests: XCTestCase {
    func testOnlyAWorkingAccountHasNoProblem() {
        XCTAssertNil(AppStore.accountProblem(for: .available))
        for status in [CKAccountStatus.noAccount, .restricted, .temporarilyUnavailable, .couldNotDetermine] {
            XCTAssertNotNil(AppStore.accountProblem(for: status), "\(status.rawValue)")
        }
    }
}
