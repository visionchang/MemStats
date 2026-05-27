import SwiftUI
import WidgetKit

@main
struct MemStatsApp: App {
    var body: some Scene {
        Window("MemStats", id: "main-window") {
            ContentView()
        }
        .defaultSize(width: 310, height: 520)
    }

    init() {
        WidgetCenter.shared.reloadAllTimelines()
    }
}
