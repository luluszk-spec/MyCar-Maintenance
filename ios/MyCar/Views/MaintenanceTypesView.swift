import SwiftData
import SwiftUI

struct MaintenanceTypesView: View {
    @Environment(AppStore.self) private var store
    @Environment(\.modelContext) private var context
    @Query(sort: MaintenanceType.listOrder) private var types: [MaintenanceType]
    @State private var kind = VehicleKind.car
    @State private var editing: MaintenanceType?
    @State private var adding = false
    @State private var typeToDelete: MaintenanceType?
    @State private var showsInUse = false

    var body: some View {
        NavigationStack {
            let visible = types.filter { $0.applies(to: kind) }
            List {
                Picker("種別", selection: $kind) {
                    ForEach(VehicleKind.allCases) { Text("\($0.emoji) \($0.label)").tag($0) }
                }
                .pickerStyle(.segmented)
                .listRowBackground(Color.clear)
                .listRowInsets(EdgeInsets())

                Section {
                    Text("最初の間隔は一般的な目安です。車種によって大きく違うので、取扱説明書やメンテナンスノートの間隔に合わせて直してください。使わない項目は、開いて「この項目を使う」をオフにできます。")
                        .font(.footnote).foregroundStyle(.secondary)
                }

                section("既定の項目", visible.filter { !$0.isCustom && !$0.isHidden })
                section("追加した項目", visible.filter { $0.isCustom && !$0.isHidden })
                section("使わない項目", visible.filter(\.isHidden))
            }
            .navigationTitle("整備項目")
            .toolbar { Button("項目を追加", systemImage: "plus") { adding = true } }
            .sheet(item: $editing) { MaintenanceTypeFormView(type: $0, kind: kind) }
            .sheet(isPresented: $adding) { MaintenanceTypeFormView(type: nil, kind: kind) }
            .alert("この項目を削除しますか？", isPresented: .init(
                get: { typeToDelete != nil }, set: { if !$0 { typeToDelete = nil } }), presenting: typeToDelete
            ) { type in
                Button("削除", role: .destructive) {
                    context.delete(type)
                    store.save()
                }
            } message: { Text($0.name) }
            .alert("削除できません", isPresented: $showsInUse) {} message: {
                Text("この項目を使った整備記録があります。先にその記録を削除してください。")
            }
        }
    }

    @ViewBuilder
    private func section(_ title: String, _ items: [MaintenanceType]) -> some View {
        if !items.isEmpty {
            Section(title) {
                ForEach(items) { type in
                    Button { editing = type } label: {
                        VStack(alignment: .leading, spacing: 2) {
                            Text(type.name).foregroundStyle(type.isHidden ? Color.secondary : Color.primary)
                            Text(type.kind == nil ? "共通 ・ \(type.intervalLabel)" : type.intervalLabel)
                                .font(.subheadline).foregroundStyle(Color.secondary)
                        }
                    }
                    .swipeActions {
                        // Same rule as the web app: built-in types and types in use cannot be deleted.
                        if type.isCustom {
                            Button("削除") {
                                if (type.records ?? []).isEmpty { typeToDelete = type } else { showsInUse = true }
                            }
                            .tint(.red)
                        }
                    }
                }
            }
        }
    }
}

struct MaintenanceTypeFormView: View {
    @Environment(AppStore.self) private var store
    @Environment(\.modelContext) private var context
    @Environment(\.dismiss) private var dismiss
    @Query private var types: [MaintenanceType]
    private let type: MaintenanceType?

    @State private var name: String
    @State private var kind: VehicleKind?
    @State private var isCheckOnly: Bool
    @State private var isUsed: Bool
    @State private var km: Int?
    @State private var months: Int?

    init(type: MaintenanceType?, kind: VehicleKind) {
        self.type = type
        _name = State(initialValue: type?.name ?? "")
        _kind = State(initialValue: type == nil ? kind : type?.kind)
        _isCheckOnly = State(initialValue: type?.isCheckOnly ?? false)
        _isUsed = State(initialValue: !(type?.isHidden ?? false))
        _km = State(initialValue: type?.intervalKm)
        _months = State(initialValue: type?.intervalMonths)
    }

    /// Items with the same name and target would be merged by `DataHousekeeping`.
    private var isDuplicate: Bool {
        if let type, type.name == name.nonBlank, type.kind == kind { return false }
        return types.contains { $0.stableId != type?.stableId && $0.name == name.nonBlank && $0.kind == kind }
    }

    var body: some View {
        NavigationStack {
            Form {
                Section {
                    LabeledContent("項目名") {
                        TextField("例: ワイパー交換", text: $name).multilineTextAlignment(.trailing)
                    }
                    Picker("対象", selection: $kind) {
                        ForEach(VehicleKind.allCases) { Text("\($0.emoji) \($0.label)").tag(VehicleKind?.some($0)) }
                        Text("共通").tag(VehicleKind?.none)
                    }
                } footer: {
                    if isDuplicate { Text("同じ名前の項目がすでにあります").foregroundStyle(.red) }
                }
                Section {
                    Toggle("都度確認", isOn: $isCheckOnly)
                    if !isCheckOnly { LabeledContent("距離の目安 (km)") { NumberField(title: "なし", value: $km) } }
                    LabeledContent(isCheckOnly ? "確認の間隔 (ヶ月)" : "期間の目安 (ヶ月)") {
                        NumberField(title: "なし", value: $months)
                    }
                } footer: {
                    Text("「都度確認」は、間隔が過ぎたときだけホームに表示します。")
                }
                Section {
                    Toggle("この項目を使う", isOn: $isUsed)
                } footer: {
                    Text("オフにすると、ホーム・車両画面・通知・記録の入力に出なくなります。これまでの記録は残ります。")
                }
            }
            .navigationTitle(type == nil ? "項目を追加" : "項目を編集")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("キャンセル") { dismiss() } }
                ToolbarItem(placement: .confirmationAction) {
                    Button("保存", action: save).disabled(name.nonBlank == nil || isDuplicate)
                }
            }
        }
    }

    private func save() {
        guard let name = name.nonBlank else { return }
        let target = type ?? MaintenanceType()
        if type == nil {
            context.insert(target)
            target.isCustom = true
        }
        target.name = name
        target.kind = kind
        target.isCheckOnly = isCheckOnly
        target.isHidden = !isUsed
        target.intervalKm = isCheckOnly ? nil : km
        // Bounded so month arithmetic stays within a sane date range.
        target.intervalMonths = months.map { min($0, 1200) }
        store.save()
        dismiss()
    }
}
