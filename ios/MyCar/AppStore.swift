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

    /// Why iCloud cannot sync, or nil when the account is fine.
    func accountProblem() async -> String? {
        guard usesCloud else { return nil }
        let status = try? await CKContainer(identifier: Self.cloudContainerId).accountStatus()
        return Self.accountProblem(for: status ?? .couldNotDetermine)
    }

    nonisolated static func accountProblem(for status: CKAccountStatus) -> String? {
        switch status {
        case .available: nil
        case .noAccount: "iCloudにサインインしていないため、同期されていません。iPhoneの設定でサインインしてください。"
        case .restricted: "この端末ではiCloudの利用が制限されているため、同期されていません。"
        case .temporarilyUnavailable: "iCloudを一時的に利用できないため、同期が止まっています。iPhoneの設定でサインインの状態を確認してください。"
        default: "iCloudの状態を確認できませんでした。"
        }
    }

    private func observeSync() {
        NotificationCenter.default.addObserver(
            forName: NSPersistentCloudKitContainer.eventChangedNotification, object: nil, queue: .main
        ) { [weak self] notification in
            guard let event = notification.userInfo?[NSPersistentCloudKitContainer.eventNotificationUserInfoKey]
                as? NSPersistentCloudKitContainer.Event, event.endDate != nil else { return }
            let (type, succeeded, message) = (event.type, event.succeeded, event.error?.localizedDescription)
            MainActor.assumeIsolated {
                guard let self else { return }
                self.syncError = succeeded ? nil : message
                if succeeded, type == .import { self.refresh() }
            }
        }
    }
}
