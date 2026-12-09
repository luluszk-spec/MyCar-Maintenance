import XCTest
@testable import MyCar

final class NotificationPlannerTests: XCTestCase {
    private let tokyo = TimeZone(identifier: "Asia/Tokyo")!
    private func date(_ text: String) -> Date { ExportFile.parseDate(text)! }
    private func type(_ id: String, km: Int? = nil, months: Int? = nil, check: Bool = false) -> ReminderEngine.TypeInput {
        .init(id: id, name: id, vehicleType: nil, intervalKm: km, intervalMonths: months, isCheckOnly: check)
    }
    private func plan(_ types: [ReminderEngine.TypeInput], last: String, now: String) -> [PlannedNotification] {
        NotificationPlanner.plan(
            vehicles: [.init(id: "v", name: "車", type: "CAR", records: types.map {
                .init(id: $0.id, typeId: $0.id, date: date(last), odometer: 0)
            })],
            types: types, now: date(now), timeZone: tokyo)
    }

    func testSchedulesWeekBeforeAndDueDayAtNineLocal() {
        let result = plan([type("oil", months: 6)], last: "2026-07-01T00:00:00Z", now: "2026-12-09T00:00:00Z")
        XCTAssertEqual(result.map(\.fireDate), [date("2026-12-25T00:00:00Z"), date("2027-01-01T00:00:00Z")])
    }

    func testSkipsPastTimesAndCheckOnlyLead() {
        XCTAssertEqual(plan([type("a", months: 6)], last: "2026-06-12T00:00:00Z", now: "2026-12-09T00:00:00Z").count, 1)
        XCTAssertEqual(plan([type("a", months: 1)], last: "2026-01-01T00:00:00Z", now: "2026-12-09T00:00:00Z").count, 0)
        XCTAssertEqual(
            plan([type("c", months: 6, check: true)], last: "2026-12-01T00:00:00Z", now: "2026-12-09T00:00:00Z").count, 1)
    }

    func testKeepsSoonest64() {
        let types = (1...50).reversed().map { (n: Int) in type("t\(n)", months: n) }
        let result = plan(types, last: "2026-12-09T00:00:00Z", now: "2026-12-09T00:00:00Z")
        XCTAssertEqual(result.count, 64)
        XCTAssertEqual(result.last?.fireDate, date("2029-08-09T00:00:00Z")) // 32 months out
    }

    func testDistanceFiresOnlyWhenCrossingALimit() {
        func messages(_ from: Int, _ to: Int) -> Int {
            func reminders(_ km: Int) -> [Reminder] {
                ReminderEngine.reminders(
                    vehicleType: "CAR", odometer: km, types: [type("oil", km: 5000)],
                    records: [.init(id: "r", typeId: "oil", date: .now, odometer: 0)])
            }
            return NotificationPlanner.distanceMessages(before: reminders(from), after: reminders(to)).count
        }
        XCTAssertEqual(messages(4000, 4499), 0)
        XCTAssertEqual(messages(4499, 4500), 1)
        XCTAssertEqual(messages(4500, 4800), 0)
        XCTAssertEqual(messages(4800, 5000), 1)
        XCTAssertEqual(messages(4000, 5200), 1)
        XCTAssertEqual(messages(5200, 5300), 0)
    }
}
