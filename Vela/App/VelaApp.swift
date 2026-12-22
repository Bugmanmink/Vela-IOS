import SwiftUI

@main
struct VelaApp: App {
    @State private var model = AppModel()
    @Environment(\.scenePhase) private var scenePhase

    var body: some Scene {
        WindowGroup {
            RootView()
                .environment(model)
                .preferredColorScheme(.dark)
                .task { await model.start() }
                .onOpenURL { model.openFile($0) }
        }
        .onChange(of: scenePhase) { _, phase in
            if phase == .background { model.saveBeforeSuspension() }
        }
    }
}
