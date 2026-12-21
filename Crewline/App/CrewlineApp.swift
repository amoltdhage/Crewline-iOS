import SwiftUI

@main
struct CrewlineApp: App {
    var body: some Scene {
        WindowGroup {
            AppEntry()
                .environment(DIContainer.shared)
        }
    }
}
