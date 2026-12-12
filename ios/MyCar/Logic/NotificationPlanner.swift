import Foundation

struct PlannedNotification: Equatable {
    let id: String
    let title: String
    let body: String
    /// Wall-clock time in the device's timezone.
    let fireAt: DateComponents
    let fireDate: Date
}

/// Decides what to notify about; `NotificationService` talks to the system.
enum NotificationPlanner {
    static let hour = 9
    static let leadDays = 7
    static let thresholdKm = 500
    /// iOS keeps at most 64 pending notifications per app.
    static let limit = 64

    struct VehicleInput {
        var id: String
        var name: String
        var type: String
        var records: [ReminderEngine.RecordInput]
    }

    /// Date-based notifications: on the due day and a week before, soonest first.
    /// Check-only types stay silent until due, so they only get the due-day one.
    static func plan(
        vehicles: [VehicleInput], types: [ReminderEngine.TypeInput], now: Date = .now, timeZone: TimeZone = .current
    ) -> [PlannedNotification] {
        var local = Calendar(identifier: .gregorian)
        local.timeZone = timeZone
        var result: [PlannedNotification] = []

        for vehicle in vehicles {
            for type in types {
                if let only = type.vehicleType, only != vehicle.type { continue }
                guard let months = type.intervalMonths,
                      let last = vehicle.records.filter({ $0.typeId == type.id }).map(\.date).max() else { continue }
                let due = Day.addMonths(months, to: last)

                for lead in type.isCheckOnly ? [0] : [leadDays, 0] {
                    let day = due.addingTimeInterval(-Double(lead) * 86_400)
                    var components = Day.calendar.dateComponents([.year, .month, .day], from: day)
                    components.hour = hour
                    guard let fireDate = local.date(from: components), fireDate > now else { continue }
                    let body = if type.isCheckOnly { CheckWording.dueMessage(type.name) }
                        else if lead == 0 { "\(type.name)の期限日です" }
                        else { "\(type.name)の期限まであと\(lead)日です（\(Day.format(due))）" }
                    result.append(.init(
                        id: "due-\(vehicle.id)-\(type.id)-\(lead)", title: vehicle.name, body: body,
                        fireAt: components, fireDate: fireDate))
                }
            }
        }
        return Array(result.sorted { ($0.fireDate, $0.id) < ($1.fireDate, $1.id) }.prefix(limit))
    }

    /// Distance-based messages for an odometer change. Only fires when a limit is crossed,
    /// so later updates below the threshold do not repeat it.
    static func distanceMessages(before: [Reminder], after: [Reminder]) -> [String] {
        let previous = Dictionary(before.map { ($0.typeId, $0) }, uniquingKeysWith: { first, _ in first })
        return after.compactMap { reminder in
            guard let km = reminder.remainingKm, let old = previous[reminder.typeId]?.remainingKm else { return nil }
            if km <= 0 && old > 0 { return "\(reminder.typeName)の時期です（\(reminder.remainingText)）" }
            if km <= thresholdKm && old > thresholdKm { return "\(reminder.typeName)まであと\(km.grouped)kmです" }
            return nil
        }
    }
}
