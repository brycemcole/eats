import SwiftUI

@main
struct EatsApp: App {
    @Environment(\.scenePhase) private var scenePhase
    @State private var account = ChatGPTAccount()
    @State private var log = FoodLog()
    @State private var reminders = ReminderCoordinator()

    var body: some Scene {
        WindowGroup {
            LogView()
                .scrollEdgeEffectStyle(.soft, for: .all)
                .environment(account)
                .environment(log)
                .environment(reminders)
                .onAppear {
                    log.onEntriesChanged = {
                        reminders.scheduleDebouncedReplan(account: account, log: log)
                    }
                }
                .task(id: scenePhase) {
                    if scenePhase == .active {
                        await reminders.planIfNeeded(account: account, log: log)
                    }
                }
        }
        .backgroundTask(.appRefresh(ReminderRules.refreshTaskIdentifier)) {
            await MainActor.run {
                reminders.scheduleBackgroundRefresh()
            }
            await reminders.planIfNeeded(account: account, log: log)
        }
    }
}
