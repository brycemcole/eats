import SwiftUI

@main
struct EatsApp: App {
    @State private var account = ChatGPTAccount()
    @State private var log = FoodLog()

    var body: some Scene {
        WindowGroup {
            LogView()
                .scrollEdgeEffectStyle(.soft, for: .all)
                .environment(account)
                .environment(log)
        }
    }
}
