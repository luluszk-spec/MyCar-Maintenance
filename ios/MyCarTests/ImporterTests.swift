import SwiftData
import XCTest
@testable import MyCar

@MainActor
final class ImporterTests: XCTestCase {
    private var container: ModelContainer!
    private var context: ModelContext { container.mainContext }

    override func setUp() async throws {
        container = try ModelContainer(
            for: Schema(AppSchema.models),
            configurations: ModelConfiguration(isStoredInMemoryOnly: true, cloudKitDatabase: .none))
    }

    private func all<T: PersistentModel>(_: T.Type) throws -> [T] { try context.fetch(FetchDescriptor<T>()) }
    private func sample() throws -> ExportFile { try ExportFile.decode(fixture("sample-export")) }

    func testImportMatchesSummary() throws {
        let result = try Importer.run(sample(), in: context)
        XCTAssertTrue(result.matches)
        XCTAssertEqual(result.actual, .init(vehicleCount: 2, maintenanceTypeCount: 21, recordCount: 4, totalCost: 12500))
        XCTAssertEqual(result.created, 27)

        let car = try XCTUnwrap(all(Vehicle.self).first { $0.name == "テスト車" })
        XCTAssertEqual(car.kind, .car)
        XCTAssertEqual(car.modelName, "プリウス")
        XCTAssertEqual(car.purchaseDate.map(Day.format), "2020/4/1")
        XCTAssertEqual(car.photoData?.starts(with: [0x89, 0x50, 0x4E, 0x47]), true)
        XCTAssertEqual(car.records?.count, 3)
        XCTAssertEqual(car.records?.filter { $0.title == "オイル交換" }.count, 2)
        XCTAssertTrue(try all(MaintenanceRecord.self).contains { $0.title == "グリップ交換" && $0.maintenanceType == nil })
    }

    func testImportedTypesKeepWebOrder() throws {
        _ = try Importer.run(sample(), in: context)
        let names = try context.fetch(FetchDescriptor(sortBy: MaintenanceType.listOrder)).map(\.name)
        XCTAssertEqual(names, try sample().maintenanceTypes.map(\.name))
    }

    func testImportingTwiceUpdatesInPlace() throws {
        _ = try Importer.run(sample(), in: context)
        try XCTUnwrap(all(Vehicle.self).first { $0.name == "テスト車" }).name = "変更後"
        let result = try Importer.run(sample(), in: context)
        XCTAssertTrue(result.matches)
        XCTAssertEqual(result.created, 0)
        XCTAssertEqual(result.updated, 27)
        XCTAssertEqual(try all(Vehicle.self).count, 2)
        XCTAssertEqual(try all(MaintenanceType.self).count, 21)
        XCTAssertEqual(try all(MaintenanceRecord.self).count, 4)
        XCTAssertFalse(try all(Vehicle.self).contains { $0.name == "変更後" })
    }

    func testImportAbsorbsDefaultTypesAndIgnoresLocalData() throws {
        try DefaultMaintenanceTypes.insert(into: context)
        let local = Vehicle(name: "ローカル")
        context.insert(local)
        let record = MaintenanceRecord()
        context.insert(record)
        record.vehicle = local
        record.cost = 999
        record.maintenanceType = try all(MaintenanceType.self).first { $0.name == "車検" && $0.kind == .car }

        let result = try Importer.run(sample(), in: context)
        XCTAssertTrue(result.matches)
        // Defaults the file also has are absorbed; the others stay alongside the file's types.
        let fileKeys = Set(try sample().maintenanceTypes.map { "\($0.vehicleType ?? "")|\($0.name)" })
        let localOnly = DefaultMaintenanceTypes.all.count { !fileKeys.contains("\($0.kind.rawValue)|\($0.name)") }
        XCTAssertEqual(try all(MaintenanceType.self).count, 21 + localOnly)
        XCTAssertEqual(record.maintenanceType?.name, "車検")
        XCTAssertNotNil(record.maintenanceType?.legacyId)
    }

    func testMismatchAndSkippedRecordsAreReported() throws {
        var json = try XCTUnwrap(JSONSerialization.jsonObject(with: fixture("sample-export")) as? [String: Any])
        var records = try XCTUnwrap(json["records"] as? [[String: Any]])
        records[0]["vehicleId"] = "missing"
        json["records"] = records
        let result = try Importer.run(ExportFile.decode(JSONSerialization.data(withJSONObject: json)), in: context)
        XCTAssertFalse(result.matches)
        XCTAssertEqual(result.skippedRecords, 1)
        XCTAssertEqual(result.actual.recordCount, 3)
    }

    func testRejectsOtherFiles() {
        XCTAssertThrowsError(try ExportFile.decode(Data("{}".utf8))) { XCTAssertEqual($0 as? ImportError, .notAnExport) }
        XCTAssertThrowsError(try ExportFile.decode(Data(#"{"formatVersion":2}"#.utf8))) {
            XCTAssertEqual($0 as? ImportError, .unsupportedVersion(2))
        }
    }

    func testParsesDatesWithAndWithoutMilliseconds() {
        XCTAssertNotNil(ExportFile.parseDate("2026-12-09T12:00:00Z"))
        XCTAssertEqual(ExportFile.parseDate("2026-12-09T12:00:00.000Z"), ExportFile.parseDate("2026-12-09T12:00:00Z"))
    }

    // MARK: Housekeeping

    func testDefaultsFromTwoDevicesAreMerged() throws {
        for (index, item) in (DefaultMaintenanceTypes.all + DefaultMaintenanceTypes.all).enumerated() {
            let type = MaintenanceType(name: item.name, kind: item.kind)
            type.createdAt = Date(timeIntervalSince1970: Double(index))
            context.insert(type)
        }
        let newer = try XCTUnwrap(all(MaintenanceType.self).max { $0.createdAt < $1.createdAt })
        let record = MaintenanceRecord()
        context.insert(record)
        record.maintenanceType = newer
        let name = newer.name

        try DataHousekeeping.run(in: context)
        let count = DefaultMaintenanceTypes.all.count
        XCTAssertEqual(try all(MaintenanceType.self).count, count)
        XCTAssertEqual(record.maintenanceType?.name, name)
        XCTAssertEqual(record.maintenanceType?.createdAt, Date(timeIntervalSince1970: Double(count - 1)))
    }

    func testSameFileImportedOnTwoDevicesIsMerged() throws {
        _ = try Importer.run(sample(), in: context)
        let car = try XCTUnwrap(all(Vehicle.self).first { $0.name == "テスト車" })
        let copy = Vehicle(name: car.name)
        copy.legacyId = car.legacyId
        context.insert(copy)
        for original in car.records ?? [] {
            let record = MaintenanceRecord(date: original.date, odometer: original.odometer)
            record.legacyId = original.legacyId
            context.insert(record)
            record.vehicle = copy
        }
        let extra = MaintenanceRecord() // added on the other device after its import
        extra.customTitle = "追加"
        context.insert(extra)
        extra.vehicle = copy
        try context.save()

        try DataHousekeeping.run(in: context)
        XCTAssertEqual(try all(Vehicle.self).count, 2)
        XCTAssertEqual(try all(MaintenanceRecord.self).count, 5)
        XCTAssertTrue(try all(MaintenanceRecord.self).allSatisfy { $0.vehicle != nil })
    }

    func testRecordIsRelinkedToTypeByName() throws {
        try DefaultMaintenanceTypes.insert(into: context)
        let vehicle = Vehicle(name: "バイク", kind: .motorcycle)
        context.insert(vehicle)
        let record = MaintenanceRecord()
        context.insert(record)
        record.vehicle = vehicle
        record.typeName = "オイル交換"
        try DataHousekeeping.run(in: context)
        XCTAssertEqual(record.maintenanceType?.kind, .motorcycle)
    }

    func testExportImportsBackWithoutDuplicates() throws {
        _ = try Importer.run(sample(), in: context)
        let car = try XCTUnwrap(all(Vehicle.self).first { $0.name == "テスト車" })
        let record = MaintenanceRecord(date: Day.today(), odometer: 13000)
        context.insert(record)
        record.vehicle = car
        record.customTitle = "洗車"
        record.cost = 1000
        try context.save()

        let exported = try ExportFile.decode(Exporter.data(from: context))
        XCTAssertTrue(exported.user.email.isEmpty)
        XCTAssertEqual(exported.summary, .init(vehicleCount: 2, maintenanceTypeCount: 21, recordCount: 5, totalCost: 13500))

        // Same database: nothing is added.
        let again = try Importer.run(exported, in: context)
        XCTAssertTrue(again.matches)
        XCTAssertEqual(again.created, 0)
        XCTAssertEqual(try all(MaintenanceRecord.self).count, 5)

        // Fresh database: everything comes back.
        let fresh = try ModelContainer(
            for: Schema(AppSchema.models),
            configurations: ModelConfiguration(isStoredInMemoryOnly: true, cloudKitDatabase: .none))
        let restored = try Importer.run(exported, in: fresh.mainContext)
        XCTAssertTrue(restored.matches)
        XCTAssertEqual(restored.actual, exported.summary)
        let photo = try fresh.mainContext.fetch(FetchDescriptor<Vehicle>()).first { $0.name == "テスト車" }?.photoData
        XCTAssertEqual(photo, car.photoData)
    }

    func testHiddenTypesLeaveRemindersAndTheMaintenanceList() throws {
        _ = try Importer.run(sample(), in: context)
        let car = try XCTUnwrap(all(Vehicle.self).first { $0.name == "テスト車" })
        let types = try context.fetch(FetchDescriptor(sortBy: MaintenanceType.listOrder))
        XCTAssertTrue(car.reminders(types: types).contains { $0.typeName == "オイル交換" })

        try XCTUnwrap(types.first { $0.name == "オイル交換" }).isHidden = true
        XCTAssertFalse(car.reminders(types: types).contains { $0.typeName == "オイル交換" })
        XCTAssertFalse(car.maintenanceItems(types: types).contains { $0.type.name == "オイル交換" })
        XCTAssertEqual(car.records?.filter { $0.title == "オイル交換" }.count, 2)
    }

    func testDefaultTypesAreUniqueAndUsable() throws {
        try DefaultMaintenanceTypes.insert(into: context)
        let types = try all(MaintenanceType.self)
        XCTAssertEqual(types.count, DefaultMaintenanceTypes.all.count)
        XCTAssertEqual(Set(types.map(DataHousekeeping.typeKey)).count, types.count)
        for type in types {
            XCTAssertTrue(type.intervalKm != nil || type.intervalMonths != nil, type.name)
            if type.isCheckOnly { XCTAssertNil(type.intervalKm, type.name); XCTAssertNotNil(type.intervalMonths, type.name) }
        }
        XCTAssertEqual(types.first { $0.name == "スパークプラグ交換" && $0.kind == .car }?.intervalKm, 100_000)
        for kind in VehicleKind.allCases {
            let names = Set(types.filter { $0.kind == kind }.map(\.name))
            XCTAssertTrue(names.isSuperset(of: ["ブレーキパッド（前）", "ブレーキパッド（後）"]), kind.label)
            XCTAssertFalse(names.contains("ブレーキパッド"), kind.label)
        }
        XCTAssertEqual(CheckWording.title("ブレーキパッド（前）"), "ブレーキパッド（前）を確認")
        let bike = Set(types.filter { $0.kind == .motorcycle }.map(\.name))
        XCTAssertTrue(bike.isSuperset(of: ["タイヤ交換（前）", "タイヤ交換（後）", "冷却水（クーラント）"]))
        XCTAssertFalse(bike.contains("タイヤ交換"))
    }
}
