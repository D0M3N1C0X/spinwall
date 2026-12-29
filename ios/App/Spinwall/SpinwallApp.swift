import SwiftUI
import SpinwallKit

@main
struct SpinwallApp: App {
    @StateObject private var model = SpinwallApp.makeModel()
    @Environment(\.scenePhase) private var phase

    var body: some Scene {
        WindowGroup {
            RootView(model: model, player: model.player)
                .preferredColorScheme(.dark) // every surface sits on the colours of a cover
        }
        .onChange(of: phase) { _, phase in
            if phase != .active { model.store.flush() }
        }
    }

    @MainActor private static func makeModel() -> AppModel {
        #if DEBUG
        if let model = TestCatalogue.modelIfAsked() { return model }
        #endif
        return AppModel(store: LibraryStore())
    }
}
