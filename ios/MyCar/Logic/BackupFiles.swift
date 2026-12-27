import CryptoKit
import Foundation

/// Rules and file operations for automatic backups. Knows nothing about iCloud, so it can be tested on any folder.
enum BackupFiles {
    static let intervalDays = 7
    static let keepCount = 10
    private static let prefix = "mycar-backup-"

    static func isDue(last: Date?, now: Date = .now) -> Bool {
        guard let last else { return true }
        // A date in the future means the clock was changed, so do not wait for it.
        return last > now || now.timeIntervalSince(last) >= Double(intervalDays) * 86_400
    }

    static func digest(_ data: Data) -> String {
        SHA256.hash(data: data).map { String(format: "%02x", $0) }.joined()
    }

    /// mycar-backup-YYYYMMDD-HHmmss.json, so names sort by date.
    static func filename(at date: Date) -> String {
        let c = Calendar(identifier: .gregorian).dateComponents([.year, .month, .day, .hour, .minute, .second], from: date)
        return prefix + String(
            format: "%04d%02d%02d-%02d%02d%02d.json", c.year!, c.month!, c.day!, c.hour!, c.minute!, c.second!)
    }

    /// False when the user has deleted the backup made at `date`.
    static func exists(at date: Date, in folder: URL) -> Bool {
        let name = filename(at: date)
        return (try? FileManager.default.contentsOfDirectory(atPath: folder.path))?
            .contains { backupName($0) == name } ?? false
    }

    /// Writes a new backup, then deletes the oldest ones beyond `keepCount`.
    static func write(_ data: Data, to folder: URL, now: Date) throws {
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        try coordinate(folder.appending(path: filename(at: now)), options: .forReplacing) {
            try data.write(to: $0, options: .atomic)
        }
        // The new backup is already safe, so a failed cleanup is not an error. The next backup tries again.
        try? prune(folder)
    }

    private static func prune(_ folder: URL) throws {
        let files = try FileManager.default.contentsOfDirectory(at: folder, includingPropertiesForKeys: nil)
            .compactMap { url in backupName(url.lastPathComponent).map { (name: $0, url: url) } }
            .sorted { $0.name > $1.name }
        for file in files.dropFirst(keepCount) {
            try coordinate(file.url, options: .forDeleting) { try FileManager.default.removeItem(at: $0) }
        }
    }

    /// The backup's name, or nil for any other file. iCloud lists a file that is not downloaded as ".<name>.icloud".
    private static func backupName(_ listed: String) -> String? {
        var name = listed
        if name.hasPrefix("."), name.hasSuffix(".icloud") { name = String(name.dropFirst().dropLast(".icloud".count)) }
        return name.hasPrefix(prefix) && name.hasSuffix(".json") ? name : nil
    }

    private static func coordinate(
        _ url: URL, options: NSFileCoordinator.WritingOptions, _ body: (URL) throws -> Void
    ) throws {
        var coordinationError: NSError?
        var result: Result<Void, Error> = .success(())
        NSFileCoordinator().coordinate(writingItemAt: url, options: options, error: &coordinationError) { url in
            result = Result { try body(url) }
        }
        if let coordinationError { throw coordinationError }
        try result.get()
    }
}
