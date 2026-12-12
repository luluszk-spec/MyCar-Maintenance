import XCTest
@testable import MyCar

final class MaintenanceItemsTests: XCTestCase {
    private func date(_ text: String) -> Date { ExportFile.parseDate(text)! }
    private func type(
        _ id: String, km: Int? = nil, months: Int? = nil, check: Bool = false, only: String? = nil
    ) -> ReminderEngine.TypeInput {
        .init(id: id, name: id, vehicleType: only, intervalKm: km, intervalMonths: months, isCheckOnly: check)
    }
    private func record(_ typeId: String, _ day: String, km: Int = 0) -> ReminderEngine.RecordInput {
        .init(id: "\(typeId)-\(day)", typeId: typeId, date: date("\(day)T00:00:00Z"), odometer: km)
    }

    func testListsEveryApplicableTypeWithRemindersFirst() {
        let types = [
            type("unrecorded", km: 5000),
            type("later", months: 12),
            type("noInterval"),
            type("bikeOnly", km: 3000, only: "MOTORCYCLE"),
            type("sooner", months: 1),
        ]
        let records = [
            record("later", "2026-12-01"), record("noInterval", "2026-05-01"), record("sooner", "2026-11-20"),
        ]
        let items = ReminderEngine.items(
            vehicleType: "CAR", odometer: 0, types: types, records: records, now: date("2026-12-09T00:00:00Z"))

        XCTAssertEqual(items.map(\.id), ["sooner", "later", "unrecorded", "noInterval"])
        XCTAssertEqual(items.map { $0.reminder != nil }, [true, true, false, false])
        XCTAssertNil(items[2].lastDone)
        XCTAssertEqual(items[3].lastDone?.id, "noInterval-2026-05-01")
    }

    func testCheckOnlyShowsNextCheckUntilDue() {
        let types = [type("check", months: 6, check: true)]
        func item(now: String) -> ReminderEngine.Item {
            ReminderEngine.items(
                vehicleType: "CAR", odometer: 0, types: types,
                records: [record("check", "2026-01-01"), record("check", "2026-06-01")],
                now: date("\(now)T00:00:00Z"))[0]
        }

        let notDue = item(now: "2026-09-01")
        XCTAssertNil(notDue.reminder)
        XCTAssertEqual(notDue.nextCheck, date("2026-12-01T00:00:00Z"))

        let due = item(now: "2026-12-09")
        XCTAssertNotNil(due.reminder)
        XCTAssertNil(due.nextCheck)
    }

    func testCheckWordingAvoidsDoubleKakunin() {
        XCTAssertEqual(CheckWording.title("タイヤ空気圧"), "タイヤ空気圧を確認")
        XCTAssertEqual(CheckWording.title("ワイパー確認"), "ワイパー確認")
        XCTAssertEqual(CheckWording.dueMessage("タイヤ空気圧"), "タイヤ空気圧を確認する時期です")
        XCTAssertEqual(CheckWording.dueMessage("ワイパー確認"), "ワイパー確認の時期です")
    }
}
