import CloudKit
import CoreData
import Observation
import SwiftData

/// Owns the database and everything that must happen after data changes.
@MainActor
@Observable
final class AppStore {
    nonisolated static let cloudContainerId = "iCloud.com.kuritayasuo.mycarmaintenance"

    let container: ModelContainer
    let backup: BackupService
    private(set) var lastSync: Date?
    private(set) var syncError: String?
    var saveError: String?
    /// Shown by RootView: the first import replaces the onboarding screen that started it.
    var importResult: ImportResult?

    private let usesCloud: Bool
    @ObservationIgnored private var refreshTask: Task<Void, Never>?

    init() {
        let environment = ProcessInfo.processInfo.environment
        var inMemory = environment["XCTestConfigurationFilePath"] != nil
        #if DEBUG
        let demoFile = environment["MYCAR_DEMO_JSON"]
        if demoFile != nil { inMemory = true }
        if environment["MYCAR_INIT_CLOUDKIT_SCHEMA"] != nil { CloudKitSchema.initialize() }
        #endif
        usesCloud = !inMemory
        var backupFolder: @Sendable () -> URL? = { nil }
        if !inMemory { backupFolder = { BackupService.iCloudDriveFolder() } }
        #if DEBUG
        if let path = environment["MYCAR_BACKUP_DIR"] { backupFolder = { URL(filePath: path) } }
        #endif
        backup = BackupService(folder: backupFolder)

        do {
            container = try ModelContainer(
                for: Schema(AppSchema.models),
                configurations: ModelConfiguration(
                    isStoredInMemoryOnly: inMemory,
                    cloudKitDatabase: inMemory ? .none : .private(Self.cloudContainerId)))
        } catch {
            fatalError("Could not open the database: \(error)")
        }

        #if DEBUG
        if let demoFile, let data = FileManager.default.contents(atPath: demoFile) {
            _ = try? Importer.run(ExportFile.decode(data), in: container.mainContext)
        }
        #endif
        if usesCloud { observeSync() }
    }

    /// Call after every user edit.
    func save() {
        do {
            try container.mainContext.save()
        } catch {
            container.mainContext.rollback()
            saveError = error.localizedDescription
        }
        refresh()
    }

    /// Debounced, because a sync can deliver many events in a row.
    func refresh() {
        refreshTask?.cancel()
        refreshTask = Task {
            try? await Task.sleep(for: .milliseconds(300))
            guard !Task.isCancelled else { return }
            let context = container.mainContext
            do { try DataHousekeeping.run(in: context) } catch { saveError = error.localizedDescription }
            await NotificationService.shared.reschedule(from: context)
        }
    }

    func backUpIfDue() async { await backup.runIfDue(from: container.mainContext) }

    func backUpNow() async -> BackupService.Outcome { await backup.run(from: container.mainContext) }

    /// Records a check-only type as done today at the vehicle's current odometer.
    func recordCheck(typeId: String, for vehicle: Vehicle) {
        let context = container.mainContext
        let descriptor = FetchDescriptor<MaintenanceType>(predicate: #Predicate { $0.stableId == typeId })
        guard let type = try? context.fetch(descriptor).first else { return }
        let record = MaintenanceRecord(date: Day.today(), odometer: vehicle.currentOdometer)
        context.insert(record)
        record.vehicle = vehicle
        record.vehicleLegacyId = vehicle.legacyId
        record.maintenanceType = type
        record.typeName = type.name
        save()
    }

    /// Updates the odometer and notifies about distance limits it crossed.
    func setOdometer(_ value: Int, for vehicle: Vehicle) {
        let types = (try? container.mainContext.fetch(FetchDescriptor<MaintenanceType>())) ?? []
        let messages = NotificationPlanner.distanceMessages(
            before: vehicle.reminders(types: types), after: vehicle.reminders(types: types, odometer: value))
        vehicle.currentOdometer = value
        let name = vehicle.name
        Task { await NotificationService.shared.notifyNow(title: name, messages: messages) }
    }

    func accountStatus() async -> String {
        guard usesCloud else { return "オフ（テスト用データ）" }
        do {
            return switch try await CKContainer(identifier: Self.cloudContainerId).accountStatus() {
            case .available: "利用できます"
            case .noAccount: "iCloudにサインインしていません"
            case .restricted: "制限されています"
            case .temporarilyUnavailable: "一時的に利用できません"
            default: "確認できません"
            }
        } catch {
            return "確認できません"
        }
    }

    private func observeSync() {
        NotificationCenter.default.addObserver(
            forName: NSPersistentCloudKitContainer.eventChangedNotification, object: nil, queue: .main
        ) { [weak self] notification in
            guard let event = notification.userInfo?[NSPersistentCloudKitContainer.eventNotificationUserInfoKey]
                as? NSPersistentCloudKitContainer.Event, let endDate = event.endDate else { return }
            let (type, succeeded, message) = (event.type, event.succeeded, event.error?.localizedDescription)
            MainActor.assumeIsolated {
                guard let self else { return }
                self.syncError = succeeded ? nil : message
                guard succeeded, type != .setup else { return }
                self.lastSync = endDate
                if type == .import { self.refresh() }
            }
        }
    }
}
