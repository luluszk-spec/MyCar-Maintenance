import SwiftData
import SwiftUI

struct RecordFormView: View {
    @Environment(AppStore.self) private var store
    @Environment(\.modelContext) private var context
    @Environment(\.dismiss) private var dismiss
    @Query(sort: MaintenanceType.listOrder) private var allTypes: [MaintenanceType]
    let vehicle: Vehicle

    /// stableId of the selected type; nil means free text.
    @State private var typeId: String?
    @State private var customTitle = ""
    @State private var date = Day.today()
    @State private var odometer: Int?
    @State private var cost: Int?
    @State private var memo = ""

    private var types: [MaintenanceType] {
        let relevant = allTypes.filter { $0.applies(to: vehicle.kind) }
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
            }
            .navigationTitle("整備記録を追加")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("キャンセル") { dismiss() } }
                ToolbarItem(placement: .confirmationAction) {
                    Button("保存", action: save).disabled(odometer == nil || (typeId == nil && customTitle.nonBlank == nil))
                }
            }
            .onAppear {
                typeId = types.first?.stableId
                odometer = vehicle.currentOdometer
            }
        }
    }

    private func save() {
        guard let odometer else { return }
        let type = typeId.flatMap { id in allTypes.first { $0.stableId == id } }
        guard type != nil || customTitle.nonBlank != nil else { return }

        let record = MaintenanceRecord(date: Day.normalize(date), odometer: odometer)
        context.insert(record)
        record.vehicle = vehicle
        record.vehicleLegacyId = vehicle.legacyId
        record.maintenanceType = type
        record.typeName = type?.name
        record.customTitle = type == nil ? customTitle.nonBlank : nil
        record.cost = cost
        record.memo = memo.nonBlank
        if odometer > vehicle.currentOdometer { store.setOdometer(odometer, for: vehicle) }
        store.save()
        dismiss()
    }
}
