import Foundation

/// Port of the retired web app's reminder logic. `ReminderParityTests` checks it against
/// results that the web app produced.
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

enum CheckWording {
    /// "タイヤ空気圧を確認"; a name that already ends in 確認 is used as it is.
    static func title(_ name: String) -> String { name.hasSuffix("確認") ? name : "\(name)を確認" }

    static func dueMessage(_ name: String) -> String {
        name.hasSuffix("確認") ? "\(name)の時期です" : "\(name)を確認する時期です"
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

        func applies(to vehicleType: String) -> Bool { self.vehicleType == nil || self.vehicleType == vehicleType }

        var intervalLabel: String {
            if isCheckOnly {
                return intervalMonths.map { "都度確認（\($0)ヶ月ごと）" } ?? "都度確認"
            }
            let parts = [intervalKm.map { "\($0.grouped)km" }, intervalMonths.map { "\($0)ヶ月" }].compactMap { $0 }
            return parts.isEmpty ? "目安なし" : parts.joined(separator: " / ")
        }
    }

    /// One entry of a vehicle's maintenance list.
    struct Item: Identifiable {
        let type: TypeInput
        /// Nil when there is nothing to count from yet, no interval, or a check that is not due.
        let reminder: Reminder?
        let lastDone: RecordInput?

        var id: String { type.id }

        /// When a check-only type is next due; only set while it is not due yet.
        var nextCheck: Date? {
            guard type.isCheckOnly, reminder == nil, let lastDone, let months = type.intervalMonths else { return nil }
            return Day.addMonths(months, to: lastDone.date)
        }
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
            if !type.applies(to: vehicleType) { continue }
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

    /// Every type that applies to the vehicle: those with a reminder first, most urgent first,
    /// then the rest in the given type order.
    static func items(
        vehicleType: String, odometer: Int, types: [TypeInput], records: [RecordInput], now: Date = .now
    ) -> [Item] {
        let applicable = types.filter { $0.applies(to: vehicleType) }
        let reminders = reminders(vehicleType: vehicleType, odometer: odometer, types: applicable, records: records, now: now)
        let typesById = Dictionary(applicable.map { ($0.id, $0) }, uniquingKeysWith: { first, _ in first })
        var lastDone: [String: RecordInput] = [:]
        for record in records {
            guard let typeId = record.typeId else { continue }
            if let current = lastDone[typeId], current.date >= record.date { continue }
            lastDone[typeId] = record
        }

        let withReminder = reminders.compactMap { reminder in
            typesById[reminder.typeId].map { Item(type: $0, reminder: reminder, lastDone: lastDone[$0.id]) }
        }
        let remindedIds = Set(reminders.map(\.typeId))
        let rest = applicable.filter { !remindedIds.contains($0.id) }.map {
            Item(type: $0, reminder: nil, lastDone: lastDone[$0.id])
        }
        return withReminder + rest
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
            types: types.filter { !$0.isHidden }.map(\.reminderInput), records: reminderRecords, now: now)
    }

    func maintenanceItems(types: [MaintenanceType], now: Date = .now) -> [ReminderEngine.Item] {
        ReminderEngine.items(
            vehicleType: typeRaw, odometer: currentOdometer,
            types: types.filter { !$0.isHidden }.map(\.reminderInput), records: reminderRecords, now: now)
    }
}
