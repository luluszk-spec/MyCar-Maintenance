import SwiftData
import UserNotifications

@MainActor
final class NotificationService: NSObject, UNUserNotificationCenterDelegate {
    static let shared = NotificationService()
    static let enabledKey = "notificationsEnabled"

    private let center = UNUserNotificationCenter.current()

    private override init() {
        super.init()
        UserDefaults.standard.register(defaults: [Self.enabledKey: true])
        center.delegate = self
    }

    private var isEnabled: Bool { UserDefaults.standard.bool(forKey: Self.enabledKey) }

    @discardableResult
    func requestAuthorization() async -> Bool {
        (try? await center.requestAuthorization(options: [.alert, .sound])) ?? false
    }

    func authorizationStatus() async -> UNAuthorizationStatus {
        await center.notificationSettings().authorizationStatus
    }

    /// Replaces all pending notifications. Planning and replacing happen without suspension,
    /// so overlapping calls cannot interleave.
    func reschedule(from context: ModelContext) async {
        let status = await authorizationStatus()
        center.removeAllPendingNotificationRequests()
        guard isEnabled, status == .authorized,
              let vehicles = try? context.fetch(FetchDescriptor<Vehicle>()),
              let types = try? context.fetch(FetchDescriptor<MaintenanceType>()) else { return }

        let plan = NotificationPlanner.plan(
            vehicles: vehicles.map {
                .init(id: $0.stableId, name: $0.name, type: $0.typeRaw, records: $0.reminderRecords)
            },
            types: types.filter { !$0.isHidden }.map(\.reminderInput))
        for item in plan {
            center.add(UNNotificationRequest(
                identifier: item.id, content: content(item.title, item.body),
                trigger: UNCalendarNotificationTrigger(dateMatching: item.fireAt, repeats: false)), withCompletionHandler: nil)
        }
    }

    func notifyNow(title: String, messages: [String]) async {
        guard isEnabled else { return }
        for message in messages {
            try? await center.add(UNNotificationRequest(
                identifier: UUID().uuidString, content: content(title, message), trigger: nil))
        }
    }

    private func content(_ title: String, _ body: String) -> UNNotificationContent {
        let content = UNMutableNotificationContent()
        content.title = title
        content.body = body
        content.sound = .default
        return content
    }

    /// Show banners while the app is open; distance notifications always fire then.
    nonisolated func userNotificationCenter(
        _ center: UNUserNotificationCenter, willPresent notification: UNNotification
    ) async -> UNNotificationPresentationOptions {
        [.banner, .list, .sound]
    }
}
