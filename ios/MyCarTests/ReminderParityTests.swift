import XCTest
@testable import MyCar

/// The fixture holds results produced by the retired web app; edit it by hand when the rules change.
final class ReminderParityTests: XCTestCase {
    struct Case: Decodable {
        struct TypeItem: Decodable { let id: String, vehicleType: String?, km: Int?, months: Int?, isCheckOnly: Bool }
        struct RecordItem: Decodable { let typeId: String?, date: String, odometer: Int }
        struct Expected: Decodable {
            let typeId: String, dueByKm: Int?, dueByDate: String?, remainingKm: Int?, remainingDays: Int?
            let isOverdue: Bool, urgencyScore: Double, isCheckOnly: Bool, historyCount: Int, isUrgent: Bool, text: String
        }
        let name: String, now: String, vehicleType: String, currentOdometer: Int
        let types: [TypeItem], records: [RecordItem], expected: [Expected]
    }

    func testMatchesWebApp() throws {
        let cases = try JSONDecoder().decode([Case].self, from: fixture("reminder-parity"))
        XCTAssertFalse(cases.isEmpty)
        for c in cases {
            let actual = ReminderEngine.reminders(
                vehicleType: c.vehicleType, odometer: c.currentOdometer,
                types: c.types.map {
                    .init(id: $0.id, name: $0.id, vehicleType: $0.vehicleType, intervalKm: $0.km,
                          intervalMonths: $0.months, isCheckOnly: $0.isCheckOnly)
                },
                records: try c.records.enumerated().map {
                    .init(id: "\($0.offset)", typeId: $0.element.typeId,
                          date: try XCTUnwrap(ExportFile.parseDate($0.element.date)), odometer: $0.element.odometer)
                },
                now: try XCTUnwrap(ExportFile.parseDate(c.now)))

            XCTAssertEqual(actual.map(\.typeId), c.expected.map(\.typeId), c.name)
            for (a, e) in zip(actual, c.expected) {
                let label = "\(c.name) / \(e.typeId)"
                XCTAssertEqual(a.dueByKm, e.dueByKm, label)
                XCTAssertEqual(a.dueByDate, e.dueByDate.flatMap(ExportFile.parseDate), label)
                XCTAssertEqual(a.remainingKm, e.remainingKm, label)
                XCTAssertEqual(a.remainingDays, e.remainingDays, label)
                XCTAssertEqual(a.isOverdue, e.isOverdue, label)
                XCTAssertEqual(a.urgencyScore, e.urgencyScore, accuracy: 1e-9, label)
                XCTAssertEqual(a.isCheckOnly, e.isCheckOnly, label)
                XCTAssertEqual(a.history.count, e.historyCount, label)
                XCTAssertEqual(a.isUrgent, e.isUrgent, label)
                XCTAssertEqual(a.remainingText, e.text, label)
            }
        }
    }

    func testTodayUsesLocalCalendarDay() throws {
        let now = try XCTUnwrap(ExportFile.parseDate("2026-12-08T20:00:00Z")) // 05:00 on Dec 9 in Tokyo
        XCTAssertEqual(Day.format(Day.today(now: now, timeZone: TimeZone(identifier: "Asia/Tokyo")!)), "2026/12/9")
    }
}

func fixture(_ name: String) throws -> Data {
    let url = try XCTUnwrap(Bundle(for: ReminderParityTests.self).url(forResource: name, withExtension: "json"))
    return try Data(contentsOf: url)
}
