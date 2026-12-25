import SwiftData
import SwiftUI

struct HomeView: View {
    @Query(sort: \Vehicle.createdAt) private var vehicles: [Vehicle]
    @Query(sort: MaintenanceType.listOrder) private var types: [MaintenanceType]
    // Keeps reminders current when only records change.
    @Query private var records: [MaintenanceRecord]
    @Environment(AppStore.self) private var store
    @State private var draft: RecordDraft?
    @State private var addingVehicle = false
    @State private var odometerVehicle: Vehicle?
    @State private var check: PendingCheck?

    /// A check-only reminder tapped on a card, waiting for the user to pick an action.
    struct PendingCheck: Identifiable {
        let vehicle: Vehicle
        let reminder: Reminder
        var id: String { "\(vehicle.stableId)-\(reminder.typeId)" }
    }

    var body: some View {
        NavigationStack {
            ScrollView {
                LazyVStack(spacing: 16) {
                    ForEach(vehicles) { vehicle in
                        VehicleCard(
                            vehicle: vehicle,
                            reminders: vehicle.reminders(types: types).filter(\.isUrgent),
                            editOdometer: { odometerVehicle = vehicle },
                            open: { open($0, for: vehicle) })
                    }
                    if !vehicles.isEmpty {
                        Button("車両を追加", systemImage: "plus.circle") { addingVehicle = true }
                            .frame(maxWidth: .infinity, alignment: .leading)
                            .padding(.horizontal, 4)
                        Text("距離で決まる整備の目安は、走行距離が新しいほど正確になります。走行距離をタップすると更新できます。")
                            .font(.footnote)
                            .foregroundStyle(.secondary)
                            .frame(maxWidth: .infinity, alignment: .leading)
                            .padding(.horizontal, 4)
                    }
                }
                .padding()
            }
            .background(Color(.systemGroupedBackground))
            .overlay {
                if vehicles.isEmpty {
                    ContentUnavailableView {
                        Label("まだ車両が登録されていません", systemImage: "car")
                    } actions: {
                        Button("車両を登録する") { addingVehicle = true }.buttonStyle(.borderedProminent)
                    }
                }
            }
            .navigationTitle("ホーム")
            .navigationDestination(for: Vehicle.self) { VehicleDetailView(vehicle: $0) }
            .toolbar {
                if vehicles.count == 1 {
                    Button("記録を追加", systemImage: "plus") { draft = RecordDraft(vehicle: vehicles[0]) }
                } else if vehicles.count > 1 {
                    Menu("記録を追加", systemImage: "plus") {
                        ForEach(vehicles) { vehicle in Button(vehicle.displayName) { draft = RecordDraft(vehicle: vehicle) } }
                    }
                }
            }
            .sheet(item: $draft) { RecordFormView(vehicle: $0.vehicle, typeId: $0.typeId) }
            .sheet(isPresented: $addingVehicle) { VehicleFormView(vehicle: nil) }
            .sheet(item: $odometerVehicle) { OdometerUpdateView(vehicles: [$0]) }
            .confirmationDialog(
                check.map { CheckWording.title($0.reminder.typeName) } ?? "",
                isPresented: .init(get: { check != nil }, set: { if !$0 { check = nil } }),
                titleVisibility: .visible, presenting: check
            ) { check in
                Button("確認済みにする（今日・現在の走行距離）") {
                    store.recordCheck(typeId: check.reminder.typeId, for: check.vehicle)
                }
                Button("記録を追加") { draft = RecordDraft(vehicle: check.vehicle, typeId: check.reminder.typeId) }
            }
        }
    }

    /// Regular items open the record form with the type chosen; check-only items ask first,
    /// since most checks need no details.
    private func open(_ reminder: Reminder, for vehicle: Vehicle) {
        if reminder.isCheckOnly {
            check = PendingCheck(vehicle: vehicle, reminder: reminder)
        } else {
            draft = RecordDraft(vehicle: vehicle, typeId: reminder.typeId)
        }
    }
}

/// A vehicle with its photo, odometer and the maintenance that is due soon.
private struct VehicleCard: View {
    let vehicle: Vehicle
    /// Urgent reminders, most urgent first.
    let reminders: [Reminder]
    let editOdometer: () -> Void
    let open: (Reminder) -> Void

    private static let badgeLimit = 2

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            NavigationLink(value: vehicle) {
                VehicleBanner(vehicle: vehicle).overlay(alignment: .topLeading) { counts.padding(10) }
            }
            .buttonStyle(.plain)

            VStack(alignment: .leading, spacing: 8) {
                HStack(alignment: .firstTextBaseline) {
                    NavigationLink(value: vehicle) {
                        VStack(alignment: .leading, spacing: 2) {
                            Text(vehicle.name).font(.headline)
                            Text(vehicle.summaryLine).font(.subheadline).foregroundStyle(.secondary)
                        }
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                    Button(action: editOdometer) {
                        Label("\(vehicle.currentOdometer.grouped) km", systemImage: "gauge.with.dots.needle.67percent")
                            .font(.subheadline)
                            .padding(.horizontal, 10)
                            .padding(.vertical, 4)
                            .background(Color.accentColor.opacity(0.12), in: Capsule())
                    }
                    .buttonStyle(.plain)
                    .foregroundStyle(Color.accentColor)
                    .accessibilityLabel("走行距離 \(vehicle.currentOdometer.grouped) km、更新する")
                }
                if !reminders.isEmpty {
                    FlowLayout(spacing: 6) {
                        ForEach(reminders.prefix(Self.badgeLimit)) { reminder in
                            Button { open(reminder) } label: { ReminderBadge(reminder: reminder) }
                                .buttonStyle(.plain)
                        }
                        if reminders.count > Self.badgeLimit {
                            NavigationLink(value: vehicle) {
                                BadgeLabel(text: "ほか\(reminders.count - Self.badgeLimit)件", icon: nil, color: .secondary)
                            }
                            .buttonStyle(.plain)
                        }
                    }
                }
            }
            .padding(14)
        }
        .background(Color(.secondarySystemGroupedBackground))
        .clipShape(RoundedRectangle(cornerRadius: 16))
    }

    /// Totals on the photo, so the state reads at a glance while scrolling.
    @ViewBuilder
    private var counts: some View {
        let overdue = reminders.filter { !$0.isCheckOnly && $0.level == .overdue }.count
        let soon = reminders.count - overdue
        HStack(spacing: 6) {
            if overdue > 0 { CountBadge(text: "期限超過 \(overdue)", icon: "exclamationmark.circle", color: .red) }
            if soon > 0 { CountBadge(text: "そろそろ \(soon)", icon: "clock", color: .orange) }
        }
    }
}

/// The 16:9 photo, or the vehicle kind's emoji when there is none.
struct VehicleBanner: View {
    let vehicle: Vehicle

    var body: some View {
        Color(.tertiarySystemFill)
            .aspectRatio(16 / 9, contentMode: .fit)
            .overlay {
                if let data = vehicle.photoData, let image = UIImage(data: data) {
                    Image(uiImage: image).resizable().scaledToFill()
                } else {
                    Text(vehicle.kind.emoji).font(.system(size: 56))
                }
            }
            .clipped()
            .contentShape(Rectangle())
            .accessibilityLabel("\(vehicle.name)の詳細")
    }
}

private struct CountBadge: View {
    let text: String
    let icon: String
    let color: Color

    var body: some View {
        Label(text, systemImage: icon)
            .font(.caption.weight(.semibold))
            .foregroundStyle(.white)
            .padding(.horizontal, 8)
            .padding(.vertical, 4)
            .background(color, in: Capsule())
    }
}

/// One due item: red when overdue, orange when due soon or time to check.
private struct ReminderBadge: View {
    let reminder: Reminder

    var body: some View {
        if reminder.isCheckOnly {
            BadgeLabel(text: CheckWording.title(reminder.typeName), icon: "magnifyingglass", color: .orange)
        } else if reminder.level == .overdue {
            BadgeLabel(text: "\(reminder.typeName) 超過", icon: "exclamationmark.circle", color: .red)
        } else {
            BadgeLabel(text: "\(reminder.typeName) \(shortRemaining)", icon: "clock", color: .orange)
        }
    }

    /// Whichever limit comes first, e.g. "あと800km" or "あと12日".
    private var shortRemaining: String {
        if let days = reminder.remainingDays, days <= 30 || reminder.remainingKm == nil { return "あと\(days)日" }
        if let km = reminder.remainingKm { return "あと\(km.grouped)km" }
        return ""
    }
}

private struct BadgeLabel: View {
    let text: String
    let icon: String?
    let color: Color

    var body: some View {
        HStack(spacing: 4) {
            if let icon { Image(systemName: icon).accessibilityHidden(true) }
            Text(text).lineLimit(1)
        }
        .font(.caption)
        .foregroundStyle(color)
        .padding(.horizontal, 8)
        .padding(.vertical, 4)
        .background(color.opacity(0.14), in: Capsule())
    }
}

/// Lays children out in rows, wrapping to the next row when one is full.
struct FlowLayout: Layout {
    var spacing: CGFloat = 8

    func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) -> CGSize {
        let rows = arrange(width: proposal.width ?? .infinity, subviews: subviews)
        return CGSize(width: proposal.width ?? rows.map(\.width).max() ?? 0, height: rows.last.map { $0.y + $0.height } ?? 0)
    }

    func placeSubviews(in bounds: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) {
        for row in arrange(width: bounds.width, subviews: subviews) {
            var x = bounds.minX
            for index in row.indices {
                let size = subviews[index].sizeThatFits(.unspecified)
                subviews[index].place(
                    at: CGPoint(x: x, y: bounds.minY + row.y),
                    proposal: ProposedViewSize(width: min(size.width, bounds.width), height: size.height))
                x += size.width + spacing
            }
        }
    }

    private struct Row { var indices: [Int] = []; var width: CGFloat = 0; var y: CGFloat = 0; var height: CGFloat = 0 }

    private func arrange(width: CGFloat, subviews: Subviews) -> [Row] {
        var rows: [Row] = []
        var current = Row()
        for index in subviews.indices {
            let size = subviews[index].sizeThatFits(.unspecified)
            if !current.indices.isEmpty, current.width + spacing + size.width > width {
                rows.append(current)
                current = Row(y: current.y + current.height + spacing)
            }
            current.width += (current.indices.isEmpty ? 0 : spacing) + size.width
            current.height = max(current.height, size.height)
            current.indices.append(index)
        }
        if !current.indices.isEmpty { rows.append(current) }
        return rows
    }
}
