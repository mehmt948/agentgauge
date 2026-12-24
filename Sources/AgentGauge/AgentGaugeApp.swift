import SwiftUI

@main struct AgentGaugeApp: App {
    var body: some Scene {
        // A single window: several would each keep their own copy of the profile list.
        Window("AgentGauge", id: "main") { ContentView() }
    }
}
