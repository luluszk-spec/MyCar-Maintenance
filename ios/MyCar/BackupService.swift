import Foundation
import Observation
import SwiftData

/// Saves the export file to the app's iCloud Drive folder when the app opens, at most once a week.
@MainActor
@Observable
final class BackupService {
    nonisolated static let enabledKey = "autoBackupEnabled"
    private static let lastDateKey = "lastBackupDate"
    private static let lastDigestKey = "lastBackupDigest"

    private(set) var lastBackup: Date?
    private(set) var errorMessage: String?

    private let defaults: UserDefaults
    /// Returns nil when iCloud Drive cannot be used. Runs off the main thread because the lookup can block.
    private let folder: @Sendable () -> URL?
    @ObservationIgnored private var isRunning = false

    init(defaults: UserDefaults = .standard, folder: @escaping @Sendable () -> URL?) {
        self.defaults = defaults
        self.folder = folder
        defaults.register(defaults: [Self.enabledKey: true])
        lastBackup = defaults.object(forKey: Self.lastDateKey) as? Date
    }

    nonisolated static func iCloudDriveFolder() -> URL? {
        FileManager.default.url(forUbiquityContainerIdentifier: AppStore.cloudContainerId)?
            .appending(path: "Documents", directoryHint: .isDirectory)
    }

    func runIfDue(from context: ModelContext, now: Date = .now) async {
        guard defaults.bool(forKey: Self.enabledKey), !isRunning,
              BackupFiles.isDue(last: lastBackup, now: now) else { return }
        isRunning = true
        defer { isRunning = false }
        do {
            // An empty database must never push out real backups.
            guard try context.fetchCount(FetchDescriptor<Vehicle>()) > 0 else { return }
            // The export contains its own date, so compare a version with a fixed one.
            let digest = BackupFiles.digest(try Exporter.data(from: context, now: .init(timeIntervalSince1970: 0)))
            guard digest != defaults.string(forKey: Self.lastDigestKey) else {
                errorMessage = nil
                return
            }
            let data = try Exporter.data(from: context, now: now)
            let folder = folder
            let saved = try await Task.detached(priority: .utility) {
                guard let url = folder() else { return false }
                try BackupFiles.write(data, to: url, now: now)
                return true
            }.value
            guard saved else {
                errorMessage = "iCloud Driveを使えません。iPhoneの設定でiCloud Driveがオンになっているか確認してください。"
                return
            }
            defaults.set(now, forKey: Self.lastDateKey)
            defaults.set(digest, forKey: Self.lastDigestKey)
            lastBackup = now
            errorMessage = nil
        } catch {
            errorMessage = error.localizedDescription
        }
    }
}
