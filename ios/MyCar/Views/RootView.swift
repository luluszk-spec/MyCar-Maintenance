import SwiftData
import SwiftUI

struct RootView: View {
    @Environment(AppStore.self) private var store
    @AppStorage("onboarded") private var onboarded = false
    @Query private var types: [MaintenanceType]
    @State private var tab = 0

    var body: some View {
        @Bindable var store = store
        Group {
            // Data arriving from iCloud ends onboarding by itself.
            if onboarded || !types.isEmpty {
                TabView(selection: $tab) {
                    HomeView().tabItem { Label("ホーム", systemImage: "house") }.tag(0)
                    VehiclesView().tabItem { Label("車両", systemImage: "car") }.tag(1)
                    MaintenanceTypesView().tabItem { Label("整備項目", systemImage: "wrench.and.screwdriver") }.tag(2)
                    CostsView().tabItem { Label("コスト", systemImage: "yensign.circle") }.tag(3)
                    SettingsView().tabItem { Label("設定", systemImage: "gearshape") }.tag(4)
                }
                .task {
                    onboarded = true
                    await NotificationService.shared.requestAuthorization()
                    store.refresh()
                }
            } else {
                OnboardingView { onboarded = true }
            }
        }
        .alert("保存できませんでした", isPresented: .init(
            get: { store.saveError != nil }, set: { if !$0 { store.saveError = nil } })
        ) {} message: { Text(store.saveError ?? "") }
        .sheet(isPresented: .init(get: { store.importResult != nil }, set: { if !$0 { store.importResult = nil } })) {
            if let result = store.importResult { ImportResultView(result: result) }
        }
    }
}

struct OnboardingView: View {
    @Environment(AppStore.self) private var store
    let finish: () -> Void

    var body: some View {
        NavigationStack {
            List {
                Section {
                    Text("最初にデータの用意のしかたを選んでください。あとから設定でも変更できます。")
                }
                Section {
                    ImportButton(title: "Web版のデータを取り込む")
                } footer: {
                    Text("Web版の「データをエクスポート」で保存したファイルを選びます。")
                }
                Section {
                    Button("新しく始める", systemImage: "sparkles") {
                        do { try DefaultMaintenanceTypes.insert(into: store.container.mainContext) } catch {
                            store.saveError = error.localizedDescription
                        }
                        finish()
                    }
                } footer: {
                    Text("オイル交換や車検など、よく使う整備項目を用意します。")
                }
                Section {
                    Button("ほかの端末のデータを使う", systemImage: "icloud.and.arrow.down", action: finish)
                } footer: {
                    Text("同じApple IDの端末で使っている場合は、iCloudから自動で届きます。")
                }
            }
            .navigationTitle("MyCarへようこそ")
        }
    }
}
