import PhotosUI
import SwiftData
import SwiftUI

struct VehicleFormView: View {
    @Environment(AppStore.self) private var store
    @Environment(\.modelContext) private var context
    @Environment(\.dismiss) private var dismiss
    private let vehicle: Vehicle?

    @State private var name: String
    @State private var kind: VehicleKind
    @State private var make: String
    @State private var modelName: String
    @State private var year: String
    @State private var grade: String
    @State private var plateNumber: String
    @State private var hasPurchaseDate: Bool
    @State private var purchaseDate: Date
    @State private var odometer: Int?
    @State private var photoData: Data?
    @State private var pickedPhoto: PhotosPickerItem?
    @State private var photoFailed = false

    init(vehicle: Vehicle?) {
        self.vehicle = vehicle
        _name = State(initialValue: vehicle?.name ?? "")
        _kind = State(initialValue: vehicle?.kind ?? .car)
        _make = State(initialValue: vehicle?.make ?? "")
        _modelName = State(initialValue: vehicle?.modelName ?? "")
        _year = State(initialValue: vehicle?.year.map(String.init) ?? "")
        _grade = State(initialValue: vehicle?.grade ?? "")
        _plateNumber = State(initialValue: vehicle?.plateNumber ?? "")
        _hasPurchaseDate = State(initialValue: vehicle?.purchaseDate != nil)
        _purchaseDate = State(initialValue: vehicle?.purchaseDate ?? Day.today())
        _odometer = State(initialValue: vehicle?.currentOdometer ?? 0)
        _photoData = State(initialValue: vehicle?.photoData)
    }

    var body: some View {
        NavigationStack {
            Form {
                Section {
                    Picker("種別", selection: $kind) {
                        ForEach(VehicleKind.allCases) { Text("\($0.emoji) \($0.label)").tag($0) }
                    }
                    .pickerStyle(.segmented)
                    LabeledContent("名前") { field("例: 愛車のプリウス", $name) }
                    LabeledContent("走行距離 (km)") { NumberField(title: "0", value: $odometer) }
                }
                Section("写真") {
                    VehiclePhoto(data: photoData).listRowInsets(EdgeInsets())
                    PhotosPicker(photoData == nil ? "写真を選ぶ" : "写真を変更", selection: $pickedPhoto, matching: .images)
                    if photoData != nil {
                        Button("写真を削除", role: .destructive) { photoData = nil; pickedPhoto = nil }
                    }
                    if photoFailed {
                        Text("この画像を読み込めませんでした。別の写真でお試しください").foregroundStyle(.red)
                    }
                }
                Section("詳細（任意）") {
                    LabeledContent("メーカー") { field("", $make) }
                    LabeledContent("車種名") { field("", $modelName) }
                    LabeledContent("年式") { field("", $year).keyboardType(.numberPad) }
                    LabeledContent("グレード") { field("", $grade) }
                    LabeledContent("ナンバー") { field("", $plateNumber) }
                    Toggle("購入日を記録", isOn: $hasPurchaseDate)
                    if hasPurchaseDate { DayPicker(title: "購入日", date: $purchaseDate) }
                }
            }
            .navigationTitle(vehicle == nil ? "車両を追加" : "車両を編集")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("キャンセル") { dismiss() } }
                ToolbarItem(placement: .confirmationAction) {
                    Button("保存", action: save).disabled(name.nonBlank == nil)
                }
            }
            .task(id: pickedPhoto) {
                guard let pickedPhoto else { return }
                photoFailed = false
                let data = try? await pickedPhoto.loadTransferable(type: Data.self)
                guard !Task.isCancelled else { return }
                if let compressed = data.flatMap(Self.compress) { photoData = compressed } else { photoFailed = true }
            }
        }
    }

    private func field(_ prompt: String, _ text: Binding<String>) -> some View {
        TextField(prompt, text: text).multilineTextAlignment(.trailing)
    }

    private func save() {
        guard let name = name.nonBlank else { return }
        let target = vehicle ?? Vehicle()
        if vehicle == nil { context.insert(target) }
        target.name = name
        target.kind = kind
        target.make = make.nonBlank
        target.modelName = modelName.nonBlank
        target.year = Int(String(year.compactMap(\.wholeNumberValue).map(String.init).joined().prefix(4)))
        target.grade = grade.nonBlank
        target.plateNumber = plateNumber.nonBlank
        target.purchaseDate = hasPurchaseDate ? Day.normalize(purchaseDate) : nil
        if target.photoData != photoData { target.photoData = photoData }
        if let odometer, odometer != target.currentOdometer { store.setOdometer(odometer, for: target) }
        store.save()
        dismiss()
    }

    /// Same limits as the web app: 1200px on the long side, JPEG quality 0.8.
    private static func compress(_ data: Data) -> Data? {
        guard let image = UIImage(data: data) else { return nil }
        let scale = min(1, 1200 / max(image.size.width, image.size.height))
        let size = CGSize(width: (image.size.width * scale).rounded(), height: (image.size.height * scale).rounded())
        let format = UIGraphicsImageRendererFormat()
        format.scale = 1
        format.opaque = true
        return UIGraphicsImageRenderer(size: size, format: format)
            .jpegData(withCompressionQuality: 0.8) { _ in image.draw(in: CGRect(origin: .zero, size: size)) }
    }
}
