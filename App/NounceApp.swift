import SwiftUI

@main
struct NounceApp: App {
    @State private var model = AppModel()

    var body: some Scene {
        WindowGroup {
            HomeView().environment(model)
        }
    }
}
