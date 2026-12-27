import SwiftData
import SwiftUI

@main
struct MyCarApp: App {
    @State private var store = AppStore()
    @Environment(\.scenePhase) private var scenePhase

    var body: some Scene {
        WindowGroup {
            RootView()
                .environment(store)
                .environment(\.locale, Locale(identifier: "ja_JP"))
                .modelContainer(store.container)
                .onChange(of: scenePhase, initial: true) { _, phase in
                    guard phase == .active else { return }
                    store.refresh()
                    Task { await store.backUpIfDue() }
                }
        }
    }
}
