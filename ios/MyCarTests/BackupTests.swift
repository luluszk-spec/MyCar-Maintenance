import SwiftData
import XCTest
@testable import MyCar

@MainActor
final class BackupTests: XCTestCase {
    private var container: ModelContainer!
    private var context: ModelContext { container.mainContext }
    private var defaults: UserDefaults!
    private var folder: URL!
    private let suite = "BackupTests"
    private let start = Date(timeIntervalSince1970: 1_800_000_000)

    override func setUp() async throws {
        container = try ModelContainer(
            for: Schema(AppSchema.models),
            configurations: ModelConfiguration(isStoredInMemoryOnly: true, cloudKitDatabase: .none))
        defaults = UserDefaults(suiteName: suite)
        defaults.removePersistentDomain(forName: suite)
        folder = FileManager.default.temporaryDirectory.appending(path: UUID().uuidString)
    }

    override func tearDown() async throws {
        defaults.removePersistentDomain(forName: suite)
        try? FileManager.default.removeItem(at: folder)
    }

    private func service() -> BackupService {
        let folder = folder!
        return BackupService(defaults: defaults) { folder }
    }
    private func day(_ n: Int) -> Date { start.addingTimeInterval(Double(n) * 86_400) }
    private func names() -> [String] {
        ((try? FileManager.default.contentsOfDirectory(atPath: folder.path)) ?? []).sorted()
    }
    private func importSample() throws { _ = try Importer.run(ExportFile.decode(fixture("sample-export")), in: context) }

    func testBackupCanBeImported() async throws {
        try importSample()
        let backup = service()
        await backup.runIfDue(from: context, now: start)
        XCTAssertNil(backup.errorMessage)
        XCTAssertEqual(backup.lastBackup, start)
        XCTAssertEqual(names(), [BackupFiles.filename(at: start)])

        let file = try ExportFile.decode(Data(contentsOf: folder.appending(path: names()[0])))
        let fresh = try ModelContainer(
            for: Schema(AppSchema.models),
            configurations: ModelConfiguration(isStoredInMemoryOnly: true, cloudKitDatabase: .none))
        let result = try Importer.run(file, in: fresh.mainContext)
        XCTAssertTrue(result.matches)
        XCTAssertEqual(result.actual.recordCount, 4)
    }

    func testWaitsAWeekAndSkipsUnchangedData() async throws {
        try importSample()
        await service().runIfDue(from: context, now: start)
        let vehicle = try XCTUnwrap(context.fetch(FetchDescriptor<Vehicle>()).first)

        // Unchanged after a week, including after a relaunch.
        await service().runIfDue(from: context, now: day(8))
        XCTAssertEqual(names().count, 1)

        vehicle.currentOdometer += 100
        await service().runIfDue(from: context, now: day(6))
        XCTAssertEqual(names().count, 1)
        await service().runIfDue(from: context, now: day(7))
        XCTAssertEqual(names().count, 2)
    }

    func testManualBackupIgnoresIntervalAndSwitchButSkipsUnchangedData() async throws {
        let backup = service()
        var outcome = await backup.run(from: context, now: start)
        XCTAssertEqual(outcome, .empty)

        try importSample()
        defaults.set(false, forKey: BackupService.enabledKey)
        outcome = await backup.run(from: context, now: start)
        XCTAssertEqual(outcome, .saved)
        outcome = await backup.run(from: context, now: start.addingTimeInterval(60))
        XCTAssertEqual(outcome, .unchanged)
        XCTAssertEqual(backup.lastBackup, start)

        try XCTUnwrap(context.fetch(FetchDescriptor<Vehicle>()).first).currentOdometer += 1
        outcome = await backup.run(from: context, now: start.addingTimeInterval(120))
        XCTAssertEqual(outcome, .saved)
        XCTAssertEqual(names().count, 2)

        // A deleted backup is made again even without changes.
        for name in names() { try FileManager.default.removeItem(at: folder.appending(path: name)) }
        outcome = await backup.run(from: context, now: start.addingTimeInterval(180))
        XCTAssertEqual(outcome, .saved)
        XCTAssertEqual(names().count, 1)
    }

    func testDoesNothingWhenOffOrEmpty() async throws {
        await service().runIfDue(from: context, now: start)
        XCTAssertEqual(names(), [])

        try importSample()
        let backup = service()
        defaults.set(false, forKey: BackupService.enabledKey)
        await backup.runIfDue(from: context, now: start)
        XCTAssertEqual(names(), [])
        XCTAssertNil(backup.lastBackup)
    }

    func testReportsUnavailableICloudAndRetries() async throws {
        try importSample()
        let unavailable = BackupService(defaults: defaults) { nil }
        await unavailable.runIfDue(from: context, now: start)
        XCTAssertNotNil(unavailable.errorMessage)
        XCTAssertNil(unavailable.lastBackup)

        await service().runIfDue(from: context, now: start)
        XCTAssertEqual(names().count, 1)
    }

    func testKeepsNewestBackupsAndOtherFiles() throws {
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        try Data().write(to: folder.appending(path: "mycar-export-20200101.json"))
        // The oldest backup, as iCloud lists it when it is not downloaded.
        try Data().write(to: folder.appending(path: ".mycar-backup-20200101-000000.json.icloud"))
        for n in 0..<12 { try BackupFiles.write(Data("{}".utf8), to: folder, now: day(n)) }
        let expected = (2..<12).map { BackupFiles.filename(at: day($0)) } + ["mycar-export-20200101.json"]
        XCTAssertEqual(names(), expected.sorted())
    }

    func testIsDue() {
        XCTAssertTrue(BackupFiles.isDue(last: nil, now: start))
        XCTAssertFalse(BackupFiles.isDue(last: start, now: day(6)))
        XCTAssertTrue(BackupFiles.isDue(last: start, now: day(7)))
        XCTAssertTrue(BackupFiles.isDue(last: day(1), now: start))
    }
}
