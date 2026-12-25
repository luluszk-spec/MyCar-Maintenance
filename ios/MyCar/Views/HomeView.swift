import SwiftData
import SwiftUI

struct HomeView: View {
    private struct Item: Identifiable {
        let vehicle: Vehicle
        let reminder: Reminder
        var id: String { "\(vehicle.stableId)-\(reminder.id)" }
    }

    @Query(sort: \Vehicle.createdAt) private var vehicles: [Vehicle]
    @Query(sort: MaintenanceType.listOrder) private var types: [MaintenanceType]
    // Keeps reminders current when only records change.
    @Query private var records: [MaintenanceRecord]
    @Environment(AppStore.self) private var store
    @State private var draft: RecordDraft?
    @State private var addingVehicle = false
    @State private var updatingOdometer = false
    @State private var showsOthers = false

    var body: some View {
        NavigationStack {
            let items = vehicles
                .flatMap { vehicle in vehicle.reminders(types: types).map { Item(vehicle: vehicle, reminder: $0) } }
                .sorted { $0.reminder.urgencyScore < $1.reminder.urgencyScore }
            let urgent = items.filter(\.reminder.isUrgent)
            let others = items.filter { !$0.reminder.isUrgent }

            List {
                if !vehicles.isEmpty {
                    Section("そろそろの整備") {
                        if items.isEmpty {
                            Text("整備記録を追加すると、次回の目安がここに表示されます").foregroundStyle(.secondary)
                        } else if urgent.isEmpty {
                            Label("期限が近い整備はありません", systemImage: "checkmark.circle").foregroundStyle(.secondary)
                        }
                        ForEach(urgent, content: row)
                    }
                    if !others.isEmpty {
                        Section {
                            DisclosureGroup("その他 \(others.count)件", isExpanded: $showsOthers) {
                                ForEach(others, content: row)
                            }
                        }
                    }
                    Section {
                        ForEach(vehicles) { vehicle in
                            NavigationLink(value: vehicle) {
                                HStack(spacing: 12) {
                                    VehicleThumbnail(vehicle: vehicle)
                                    VStack(alignment: .leading, spacing: 2) {
                                        Text(vehicle.name).font(.headline)
                                        Text(vehicle.summaryLine).font(.subheadline).foregroundStyle(.secondary)
                                    }
                                    Spacer()
                                    Text("\(vehicle.currentOdometer.grouped) km").foregroundStyle(.secondary)
                                }
                            }
                        }
                        Button("走行距離を更新", systemImage: "gauge.with.dots.needle.67percent") { updatingOdometer = true }
                        Button("車両を追加", systemImage: "plus.circle") { addingVehicle = true }
                    } header: {
                        Text("車両")
                    } footer: {
                        Text("距離で決まる整備の目安は、走行距離が新しいほど正確になります。")
                    }
                }
            }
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
            .sheet(isPresented: $updatingOdometer) { OdometerUpdateView(vehicles: vehicles) }
        }
    }

    /// Tapping opens the record form with this type chosen; check-only rows expand to their
    /// history and a button that records the check.
    @ViewBuilder
    private func row(_ item: Item) -> some View {
        if item.reminder.isCheckOnly {
            ReminderRow(reminder: item.reminder, vehicleName: item.vehicle.displayName) {
                store.recordCheck(typeId: item.reminder.typeId, for: item.vehicle)
            }
        } else {
            Button { draft = RecordDraft(vehicle: item.vehicle, typeId: item.reminder.typeId) } label: {
                ReminderRow(reminder: item.reminder, vehicleName: item.vehicle.displayName).foregroundStyle(Color.primary)
            }
        }
    }
}
