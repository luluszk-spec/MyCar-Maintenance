import SwiftUI

/// Updates the odometer of the given vehicles; the home screen opens it for one vehicle.
struct OdometerUpdateView: View {
    @Environment(AppStore.self) private var store
    @Environment(\.dismiss) private var dismiss
    let vehicles: [Vehicle]

    /// Keyed by stableId; a missing key means the field is empty.
    @State private var values: [String: Int]
    @State private var confirmingDecrease = false

    init(vehicles: [Vehicle]) {
        self.vehicles = vehicles
        _values = State(initialValue: Dictionary(
            vehicles.map { ($0.stableId, $0.currentOdometer) }, uniquingKeysWith: { first, _ in first }))
    }

    private var changed: [(Vehicle, Int)] {
        vehicles.compactMap { vehicle in
            values[vehicle.stableId].flatMap { $0 == vehicle.currentOdometer ? nil : (vehicle, $0) }
        }
    }

    var body: some View {
        NavigationStack {
            Form {
                ForEach(vehicles) { vehicle in
                    Section {
                        LabeledContent("走行距離 (km)") {
                            NumberField(title: vehicle.currentOdometer.grouped, value: .init(
                                get: { values[vehicle.stableId] }, set: { values[vehicle.stableId] = $0 }))
                        }
                    } header: {
                        Text(vehicle.displayName)
                    } footer: {
                        Text("前回 \(vehicle.currentOdometer.grouped) km")
                    }
                }
            }
            .navigationTitle("走行距離を更新")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("キャンセル") { dismiss() } }
                ToolbarItem(placement: .confirmationAction) {
                    Button("保存") {
                        if changed.contains(where: { $1 < $0.currentOdometer }) { confirmingDecrease = true } else { save() }
                    }
                    .disabled(changed.isEmpty)
                }
            }
            .alert("走行距離が前回より小さくなります", isPresented: $confirmingDecrease) {
                Button("保存する", action: save)
                Button("戻る", role: .cancel) {}
            } message: {
                Text("入力ミスがないか確かめてください。このまま保存しますか？")
            }
        }
    }

    private func save() {
        for (vehicle, odometer) in changed { store.setOdometer(odometer, for: vehicle) }
        store.save()
        dismiss()
    }
}
