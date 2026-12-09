import Foundation

/// Port of the web app's src/lib/maintenance.ts. `ReminderParityTests` checks it against
/// results generated from that file.
struct Reminder: Identifiable {
    enum Level { case overdue, soon, ok }

    let typeId: String
    let typeName: String
    var dueByKm: Int?
    var dueByDate: Date?
    var remainingKm: Int?
    var remainingDays: Int?
    let isOverdue: Bool
    /// Lower is more urgent. Kilometres are converted to day-equivalents for sorting only.
    let urgencyScore: Double
    let isCheckOnly: Bool
    /// Filled for check-only reminders: all past records, newest first.
    var history: [ReminderEngine.RecordInput] = []

    var id: String { typeId }

    /// Overdue, or due within about a month.
    var isUrgent: Bool { isCheckOnly || isOverdue || urgencyScore <= 30 }

    var level: Level {
        if isOverdue { return .overdue }
        if let remainingDays, remainingDays <= 30 { return .soon }
        if let remainingKm, remainingKm <= 1000 { return .soon }
        return .ok
    }

    var remainingText: String {
        var parts: [String] = []
        if let km = remainingKm { parts.append(km >= 0 ? "あと\(km.grouped)km" : "\((-km).grouped)km超過") }
        if let days = remainingDays { parts.append(days >= 0 ? "あと\(days)日" : "\(-days)日超過") }
        return parts.isEmpty ? "-" : parts.joined(separator: " / ")
    }
}

enum ReminderEngine {
    struct TypeInput {
        var id: String
        var name: String
        var vehicleType: String?
        var intervalKm: Int?
        var intervalMonths: Int?
        var isCheckOnly: Bool
    }

    struct RecordInput: Identifiable {
        var id: String
        var typeId: String?
        var date: Date
        var odometer: Int
        var cost: Int?
        var memo: String?
    }

    private static let kmPerDay = 20.0

    /// Types without any record are skipped: there is no "last done" point to count from.
    static func reminders(
        vehicleType: String, odometer: Int, types: [TypeInput], records: [RecordInput], now: Date = .now
    ) -> [Reminder] {
        var result: [Reminder] = []

        for type in types {
            if let only = type.vehicleType, only != vehicleType { continue }
            if type.intervalKm == nil && type.intervalMonths == nil { continue }

            let history = records.filter { $0.typeId == type.id }.sorted { $0.date > $1.date }
            guard let last = history.first else { continue }

            let dueByDate = type.intervalMonths.map { Day.addMonths($0, to: last.date) }
            let remainingDays = dueByDate.map { Int(($0.timeIntervalSince(now) / 86_400).rounded(.up)) }

            if type.isCheckOnly {
                guard let remainingDays, remainingDays <= 0 else { continue }
                result.append(Reminder(
                    typeId: type.id, typeName: type.name, dueByDate: dueByDate, remainingDays: remainingDays,
                    isOverdue: true, urgencyScore: Double(remainingDays), isCheckOnly: true, history: history))
                continue
            }

            let dueByKm = type.intervalKm.map { last.odometer + $0 }
            let remainingKm = dueByKm.map { $0 - odometer }
            let scores = [remainingDays.map(Double.init), remainingKm.map { Double($0) / kmPerDay }].compactMap { $0 }

            result.append(Reminder(
                typeId: type.id, typeName: type.name, dueByKm: dueByKm, dueByDate: dueByDate,
                remainingKm: remainingKm, remainingDays: remainingDays,
                isOverdue: (remainingKm ?? 1) <= 0 || (remainingDays ?? 1) <= 0,
                urgencyScore: scores.min() ?? .infinity, isCheckOnly: false))
        }

        // Keep input order for equal scores, like JavaScript's stable sort.
        return result.enumerated()
            .sorted { ($0.element.urgencyScore, $0.offset) < ($1.element.urgencyScore, $1.offset) }
            .map(\.element)
    }
}

extension MaintenanceType {
    var reminderInput: ReminderEngine.TypeInput {
        .init(id: stableId, name: name, vehicleType: vehicleTypeRaw, intervalKm: intervalKm,
              intervalMonths: intervalMonths, isCheckOnly: isCheckOnly)
    }
}

extension Vehicle {
    var reminderRecords: [ReminderEngine.RecordInput] {
        (records ?? []).map {
            .init(id: $0.stableId, typeId: $0.maintenanceType?.stableId, date: $0.date,
                  odometer: $0.odometer, cost: $0.cost, memo: $0.memo)
        }
    }

    func reminders(types: [MaintenanceType], odometer: Int? = nil, now: Date = .now) -> [Reminder] {
        ReminderEngine.reminders(
            vehicleType: typeRaw, odometer: odometer ?? currentOdometer,
            types: types.map(\.reminderInput), records: reminderRecords, now: now)
    }
}
