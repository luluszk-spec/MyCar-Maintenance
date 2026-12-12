import SwiftData
import SwiftUI

/// A request to open the record form for a vehicle, optionally with a type already chosen.
struct RecordDraft: Identifiable {
    let vehicle: Vehicle
    var typeId: String?
    var id: String { "\(vehicle.stableId)-\(typeId ?? "")" }
}

/// Adds a record, or edits and deletes an existing one.
struct RecordFormView: View {
    @Environment(AppStore.self) private var store
    @Environment(\.modelContext) private var context
    @Environment(\.dismiss) private var dismiss
    @Query(sort: MaintenanceType.listOrder) private var allTypes: [MaintenanceType]
    let vehicle: Vehicle
    private let record: MaintenanceRecord?
    /// Kept so the picker can still list a type that no longer applies to the vehicle.
    private let originalTypeId: String?
    private let choosesFirstType: Bool

    /// stableId of the selected type; nil means free text.
    @State private var typeId: String?
    @State private var customTitle: String
    @State private var date: Date
    @State private var odometer: Int?
    @State private var cost: Int?
    @State private var memo: String
    @State private var confirmingDelete = false
    /// Set when the odometer is below an earlier record's.
    @State private var lowerThan: Int?

    init(vehicle: Vehicle, record: MaintenanceRecord? = nil, typeId: String? = nil) {
        self.vehicle = vehicle
        self.record = record
        let selected = record.map { $0.maintenanceType?.stableId } ?? typeId
        originalTypeId = selected
        choosesFirstType = record == nil && typeId == nil
        _typeId = State(initialValue: selected)
        _customTitle = State(initialValue: record?.maintenanceType == nil ? record?.customTitle ?? record?.typeName ?? "" : "")
        _date = State(initialValue: record?.date ?? Day.today())
        _odometer = State(initialValue: record?.odometer ?? vehicle.currentOdometer)
        _cost = State(initialValue: record?.cost)
        _memo = State(initialValue: record?.memo ?? "")
    }

    private var types: [MaintenanceType] {
        let relevant = allTypes.filter {
            ($0.applies(to: vehicle.kind) && !$0.isHidden) || $0.stableId == originalTypeId
        }
        return relevant.filter { !$0.isCustom } + relevant.filter(\.isCustom)
    }

    var body: some View {
        NavigationStack {
            Form {
                Section {
                    Picker("整備項目", selection: $typeId) {
                        ForEach(types) { Text($0.name).tag(String?.some($0.stableId)) }
                        Text("自由入力...").tag(String?.none)
                    }
                    if typeId == nil { TextField("例: エアコンフィルター交換", text: $customTitle) }
                }
                Section {
                    DayPicker(title: "日付", date: $date)
                    LabeledContent("走行距離 (km)") { NumberField(title: "必須", value: $odometer) }
                    LabeledContent("費用 (円)") { NumberField(title: "任意", value: $cost) }
                }
                Section("メモ（任意）") {
                    TextField("メモ", text: $memo, axis: .vertical).lineLimit(3...)
                }
                if record != nil {
                    Section {
                        Button("この記録を削除", role: .destructive) { confirmingDelete = true }
                    }
                }
            }
            .navigationTitle(record == nil ? "整備記録を追加" : "整備記録を編集")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("キャンセル") { dismiss() } }
                ToolbarItem(placement: .confirmationAction) {
                    Button("保存", action: confirmAndSave).disabled(odometer == nil || (typeId == nil && customTitle.nonBlank == nil))
                }
            }
            .onAppear {
                if choosesFirstType && typeId == nil { typeId = types.first?.stableId }
            }
            .alert("走行距離が前の記録より小さくなっています", isPresented: .init(
                get: { lowerThan != nil }, set: { if !$0 { lowerThan = nil } }), presenting: lowerThan
            ) { _ in
                Button("保存する", action: save)
                Button("戻る", role: .cancel) {}
            } message: { previous in
                Text("この日付までの記録では\(previous.grouped) kmまで走っています。入力ミスがないか確かめてください。")
            }
            .alert("この整備記録を削除しますか？", isPresented: $confirmingDelete) {
                Button("削除", role: .destructive, action: delete)
            }
        }
    }

    /// Highest odometer among the vehicle's other records up to this record's date.
    private var previousOdometer: Int? {
        let day = Day.normalize(date)
        return (vehicle.records ?? [])
            .filter { $0.stableId != record?.stableId && $0.date <= day }
            .map(\.odometer).max()
    }

    private func confirmAndSave() {
        if let odometer, let previous = previousOdometer, odometer < previous { lowerThan = previous } else { save() }
    }

    private func save() {
        guard let odometer else { return }
        let type = typeId.flatMap { id in allTypes.first { $0.stableId == id } }
        guard type != nil || customTitle.nonBlank != nil else { return }

        let target = record ?? MaintenanceRecord()
        if record == nil {
            context.insert(target)
            target.vehicle = vehicle
            target.vehicleLegacyId = vehicle.legacyId
        }
        target.date = Day.normalize(date)
        target.odometer = odometer
        target.maintenanceType = type
        target.typeName = type?.name
        target.customTitle = type == nil ? customTitle.nonBlank : nil
        target.cost = cost
        target.memo = memo.nonBlank
        if odometer > vehicle.currentOdometer { store.setOdometer(odometer, for: vehicle) }
        store.save()
        dismiss()
    }

    private func delete() {
        guard let record else { return }
        dismiss()
        context.delete(record)
        store.save()
    }
}
