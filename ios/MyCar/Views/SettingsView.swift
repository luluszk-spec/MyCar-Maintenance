import SwiftData
import SwiftUI
import UniformTypeIdentifiers
import UserNotifications

struct SettingsView: View {
    @Environment(AppStore.self) private var store
    @Environment(\.scenePhase) private var scenePhase
    @Environment(\.openURL) private var openURL
    @AppStorage(NotificationService.enabledKey) private var notificationsEnabled = true
    @Query private var types: [MaintenanceType]
    @State private var accountStatus = "確認中..."
    @State private var notificationsDenied = false

    var body: some View {
        NavigationStack {
            List {
                Section {
                    ImportButton(title: "Web版のデータを取り込む")
                    if types.isEmpty {
                        Button("既定の整備項目を追加", systemImage: "sparkles") {
                            do { try DefaultMaintenanceTypes.insert(into: store.container.mainContext) } catch {
                                store.saveError = error.localizedDescription
                            }
                        }
                    }
                } header: {
                    Text("データ")
                } footer: {
                    Text("もう一度取り込むと、前に取り込んだ車両・整備項目・記録はWeb版の内容で上書きされます。")
                }

                Section("iCloud") {
                    LabeledContent("状態", value: accountStatus)
                    LabeledContent("最後の同期") {
                        if let date = store.lastSync { Text(date, format: .dateTime.month().day().hour().minute()) } else { Text("-") }
                    }
                    if let error = store.syncError {
                        Text("同期エラー: \(error)").font(.footnote).foregroundStyle(.red)
                    }
                }

                Section {
                    Toggle("整備の時期を通知", isOn: $notificationsEnabled)
                    if notificationsEnabled && notificationsDenied {
                        Button("iPhoneの設定で通知を許可する") {
                            if let url = URL(string: UIApplication.openNotificationSettingsURLString) { openURL(url) }
                        }
                    }
                } header: {
                    Text("通知")
                } footer: {
                    Text("期限の\(NotificationPlanner.leadDays)日前と当日の朝\(NotificationPlanner.hour)時、走行距離の更新で残り\(NotificationPlanner.thresholdKm)km以下になったときにお知らせします。")
                }
            }
            .navigationTitle("設定")
            .task(id: scenePhase) {
                accountStatus = await store.accountStatus()
                notificationsDenied = await NotificationService.shared.authorizationStatus() == .denied
            }
            .onChange(of: notificationsEnabled) { store.refresh() }
        }
    }
}

/// Picks an export file, confirms whose data it is and imports it.
struct ImportButton: View {
    @Environment(AppStore.self) private var store
    let title: String

    @State private var picking = false
    @State private var pending: ExportFile?
    @State private var errorMessage: String?

    var body: some View {
        Button(title, systemImage: "square.and.arrow.down") { picking = true }
            .fileImporter(isPresented: $picking, allowedContentTypes: [.json]) { selection in
                do {
                    let url = try selection.get()
                    let scoped = url.startAccessingSecurityScopedResource()
                    defer { if scoped { url.stopAccessingSecurityScopedResource() } }
                    pending = try ExportFile.decode(Data(contentsOf: url))
                } catch {
                    errorMessage = error.localizedDescription
                }
            }
            .alert("このデータを取り込みますか？", isPresented: .init(
                get: { pending != nil }, set: { if !$0 { pending = nil } }), presenting: pending
            ) { file in
                Button("取り込む") {
                    do {
                        store.importResult = try Importer.run(file, in: store.container.mainContext)
                        store.refresh()
                    } catch {
                        errorMessage = error.localizedDescription
                    }
                }
                Button("キャンセル", role: .cancel) {}
            } message: { file in
                Text("\(file.user.name ?? file.user.email) さんのデータ\n車両\(file.summary.vehicleCount)台・整備記録\(file.summary.recordCount)件")
            }
            .alert("取り込めませんでした", isPresented: .init(
                get: { errorMessage != nil }, set: { if !$0 { errorMessage = nil } })
            ) {} message: { Text(errorMessage ?? "") }
    }
}

struct ImportResultView: View {
    @Environment(\.dismiss) private var dismiss
    let result: ImportResult

    var body: some View {
        NavigationStack {
            List {
                Section {
                    Label(
                        result.matches ? "Web版と一致しました" : "Web版と一致しない項目があります",
                        systemImage: result.matches ? "checkmark.circle.fill" : "exclamationmark.triangle.fill")
                        .font(.headline)
                        .foregroundStyle(result.matches ? .green : .orange)
                }
                Section("照合（アプリ / Web版）") {
                    row("車両", \.vehicleCount, "台")
                    row("整備項目", \.maintenanceTypeCount, "件")
                    row("整備記録", \.recordCount, "件")
                    row("合計費用", \.totalCost, "円")
                }
                Section("内訳") {
                    LabeledContent("新しく追加", value: "\(result.created)件")
                    LabeledContent("上書き", value: "\(result.updated)件")
                    LabeledContent("スキップした記録", value: "\(result.skippedRecords)件")
                    LabeledContent("読み込めなかった写真", value: "\(result.skippedPhotos)件")
                }
            }
            .navigationTitle("取り込み結果")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar { Button("完了") { dismiss() } }
        }
    }

    private func row(_ title: String, _ value: KeyPath<ExportFile.Summary, Int>, _ unit: String) -> some View {
        let (actual, expected) = (result.actual[keyPath: value], result.expected[keyPath: value])
        return LabeledContent(title) {
            HStack {
                Text("\(actual.grouped) / \(expected.grouped)\(unit)")
                Image(systemName: actual == expected ? "checkmark" : "xmark")
                    .foregroundStyle(actual == expected ? .green : .red)
                    .accessibilityLabel(actual == expected ? "一致" : "不一致")
            }
        }
    }
}
