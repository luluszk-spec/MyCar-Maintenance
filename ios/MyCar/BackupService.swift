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

    enum Outcome: Equatable { case saved, unchanged, empty, busy, failed(String) }

    func runIfDue(from context: ModelContext, now: Date = .now) async {
        guard defaults.bool(forKey: Self.enabledKey), BackupFiles.isDue(last: lastBackup, now: now) else { return }
        await run(from: context, now: now)
    }

    /// Backs up regardless of the switch and the interval. Unchanged data is not saved again,
    /// so repeated runs cannot push out older backups.
    @discardableResult
    func run(from context: ModelContext, now: Date = .now) async -> Outcome {
        guard !isRunning else { return .busy }
        isRunning = true
        defer { isRunning = false }
        let outcome: Outcome
        do { outcome = try await save(from: context, now: now) } catch { outcome = .failed(error.localizedDescription) }
        if case .failed(let message) = outcome { errorMessage = message } else { errorMessage = nil }
        return outcome
    }

    private func save(from context: ModelContext, now: Date) async throws -> Outcome {
        // An empty database must never push out real backups.
        guard try context.fetchCount(FetchDescriptor<Vehicle>()) > 0 else { return .empty }
        // The export contains its own date, so compare a version with a fixed one.
        let digest = BackupFiles.digest(try Exporter.data(from: context, now: .init(timeIntervalSince1970: 0)))
        let previous = digest == defaults.string(forKey: Self.lastDigestKey) ? lastBackup : nil
        let data = try Exporter.data(from: context, now: now)
        let folder = folder
        let outcome: Outcome = try await Task.detached(priority: .utility) {
            guard let url = folder() else {
                return .failed("iCloud Driveを使えません。iPhoneの設定でiCloud Driveがオンになっているか確認してください。")
            }
            if let previous, BackupFiles.exists(at: previous, in: url) { return .unchanged }
            try BackupFiles.write(data, to: url, now: now)
            return .saved
        }.value
        if outcome == .saved {
            defaults.set(now, forKey: Self.lastDateKey)
            defaults.set(digest, forKey: Self.lastDigestKey)
            lastBackup = now
        }
        return outcome
    }
}
