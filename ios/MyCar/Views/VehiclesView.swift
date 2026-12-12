import SwiftData
import SwiftUI

struct VehiclesView: View {
    @Query(sort: \Vehicle.createdAt) private var vehicles: [Vehicle]
    @State private var adding = false

    var body: some View {
        NavigationStack {
            List(vehicles) { vehicle in
                Section {
                    VehiclePhoto(data: vehicle.photoData).listRowInsets(EdgeInsets())
                    NavigationLink(value: vehicle) {
                        HStack {
                            VStack(alignment: .leading, spacing: 2) {
                                Text(vehicle.displayName).font(.headline)
                                Text(vehicle.summaryLine).font(.subheadline).foregroundStyle(.secondary)
                            }
                            Spacer()
                            Text("\(vehicle.currentOdometer.grouped) km").foregroundStyle(.secondary)
                        }
                    }
                }
            }
            .listSectionSpacing(.compact)
            .overlay {
                if vehicles.isEmpty { ContentUnavailableView("まだ車両が登録されていません", systemImage: "car") }
            }
            .navigationTitle("車両")
            .navigationDestination(for: Vehicle.self) { VehicleDetailView(vehicle: $0) }
            .toolbar { Button("車両を追加", systemImage: "plus") { adding = true } }
            .sheet(isPresented: $adding) { VehicleFormView(vehicle: nil) }
        }
    }
}

extension Vehicle {
    var summaryLine: String {
        let model = [make, modelName, year.map { "(\(String($0)))" }].compactMap { $0 }.joined(separator: " ")
        return model.isEmpty ? kind.label : "\(kind.label) ・ \(model)"
    }
}

struct VehicleDetailView: View {
    @Environment(AppStore.self) private var store
    @Environment(\.modelContext) private var context
    @Environment(\.dismiss) private var dismiss
    @Query(sort: MaintenanceType.listOrder) private var types: [MaintenanceType]
    let vehicle: Vehicle

    @State private var odometer: Int?
    @State private var editing = false
    @State private var draft: RecordDraft?
    @State private var editingRecord: MaintenanceRecord?
    @State private var confirmingDelete = false
    @State private var confirmingDecrease = false
    @State private var recordToDelete: MaintenanceRecord?

    var body: some View {
        // A vehicle deleted here or on another device must not be read any more.
        if vehicle.modelContext == nil || vehicle.isDeleted {
            ContentUnavailableView("この車両は削除されました", systemImage: "car")
        } else {
            content
        }
    }

    private var content: some View {
        List {
            Section {
                VehiclePhoto(data: vehicle.photoData).listRowInsets(EdgeInsets())
                info("車種", vehicle.summaryLine)
                info("グレード", vehicle.grade)
                info("ナンバー", vehicle.plateNumber)
                info("購入日", vehicle.purchaseDate.map(Day.format))
            }

            Section("走行距離 (km)") {
                HStack {
                    NumberField(title: "走行距離", value: $odometer)
                    Button("更新") {
                        guard let odometer else { return }
                        NumberField.dismissKeyboard()
                        if odometer < vehicle.currentOdometer { confirmingDecrease = true } else { updateOdometer() }
                    }
                    .buttonStyle(.bordered)
                    .disabled(odometer == nil || odometer == vehicle.currentOdometer)
                }
            }

            let items = vehicle.maintenanceItems(types: types)
            if !items.isEmpty {
                let unrecorded = items.filter { $0.lastDone == nil }
                Section("メンテナンス項目") {
                    ForEach(items.filter { $0.lastDone != nil }, content: itemRow)
                    if !unrecorded.isEmpty {
                        DisclosureGroup("記録のない項目 \(unrecorded.count)件") {
                            ForEach(unrecorded, content: itemRow)
                        }
                    }
                }
            }

            Section("整備履歴") {
                let groups = historyGroups
                if groups.isEmpty { Text("まだ記録がありません").foregroundStyle(.secondary) }
                ForEach(groups, id: \.key) { group in
                    recordRow(group.records[0])
                    if group.records.count > 1 {
                        DisclosureGroup("過去の記録 \(group.records.count - 1)件") {
                            ForEach(group.records.dropFirst(), content: recordRow)
                        }
                        .font(.subheadline)
                        .foregroundStyle(.secondary)
                    }
                }
            }

            Section {
                Button("この車両を削除する", role: .destructive) { confirmingDelete = true }
            }
        }
        .navigationTitle(vehicle.displayName)
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            Button("編集") { editing = true }
            Button("整備記録を追加", systemImage: "plus") { draft = RecordDraft(vehicle: vehicle) }
        }
        .onChange(of: vehicle.currentOdometer, initial: true) { _, new in odometer = new }
        .sheet(isPresented: $editing) { VehicleFormView(vehicle: vehicle) }
        .sheet(item: $draft) { RecordFormView(vehicle: $0.vehicle, typeId: $0.typeId) }
        .sheet(item: $editingRecord) { RecordFormView(vehicle: vehicle, record: $0) }
        .alert("走行距離が前回より小さくなります", isPresented: $confirmingDecrease) {
            Button("更新する", action: updateOdometer)
            Button("戻る", role: .cancel) {}
        } message: {
            Text("前回は\(vehicle.currentOdometer.grouped) kmです。入力ミスがないか確かめてください。")
        }
        .alert("\(vehicle.name) を削除しますか？", isPresented: $confirmingDelete) {
            Button("削除", role: .destructive) {
                dismiss()
                context.delete(vehicle)
                store.save()
            }
        } message: {
            Text("整備記録もすべて削除されます。")
        }
        .alert("この整備記録を削除しますか？", isPresented: .init(
            get: { recordToDelete != nil }, set: { if !$0 { recordToDelete = nil } }), presenting: recordToDelete
        ) { record in
            Button("削除", role: .destructive) {
                context.delete(record)
                store.save()
            }
        }
    }

    private func updateOdometer() {
        guard let odometer else { return }
        store.setOdometer(odometer, for: vehicle)
        store.save()
    }

    @ViewBuilder
    private func info(_ title: String, _ value: String?) -> some View {
        if let value { LabeledContent(title, value: value) }
    }

    /// Tapping opens the record form with this type chosen.
    private func itemRow(_ item: ReminderEngine.Item) -> some View {
        Button { draft = RecordDraft(vehicle: vehicle, typeId: item.type.id) } label: {
            MaintenanceItemRow(item: item).foregroundStyle(Color.primary)
        }
        .swipeActions {
            if item.type.isCheckOnly {
                Button("確認済み", systemImage: "checkmark") { store.recordCheck(typeId: item.type.id, for: vehicle) }
                    .tint(.green)
            }
        }
    }

    private func recordRow(_ record: MaintenanceRecord) -> some View {
        Button { editingRecord = record } label: {
            VStack(alignment: .leading, spacing: 2) {
                Text(record.title).font(.body).foregroundStyle(.primary)
                Text(record.detailLine).font(.subheadline).foregroundStyle(.secondary)
                if let memo = record.memo { Text(memo).font(.subheadline).foregroundStyle(.secondary) }
            }
            .foregroundStyle(Color.primary)
        }
        .swipeActions {
            Button("削除") { recordToDelete = record }.tint(.red)
        }
    }

    /// Newest first; groups are ordered by their latest record.
    private var historyGroups: [(key: String, records: [MaintenanceRecord])] {
        let sorted = (vehicle.records ?? []).sorted { ($0.date, $0.createdAt) > ($1.date, $1.createdAt) }
        var order: [String] = []
        var groups: [String: [MaintenanceRecord]] = [:]
        for record in sorted {
            if groups[record.groupKey] == nil { order.append(record.groupKey) }
            groups[record.groupKey, default: []].append(record)
        }
        return order.map { ($0, groups[$0]!) }
    }
}
