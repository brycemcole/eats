import BackgroundTasks
import Foundation
import UserNotifications

enum ReminderRules {
    static let minimumLeadMinutes = 60
    static let horizonHours = 30
    static let minimumSpacingMinutes = 90
    static let maxPerDay = 4
    static let maxTotal = 6
    static let staleInterval: TimeInterval = 90 * 60
    static let identifierPrefix = "eats.coach."
    static let refreshTaskIdentifier = "com.brycecole.eats.reminders-refresh"
}

struct ReminderPreferences: Codable, Equatable, Sendable {
    var isEnabled = false
    var quietStartHour = 22
    var quietEndHour = 8
    var goalsNote = ""

    func isInQuietHours(_ date: Date, calendar: Calendar = .current) -> Bool {
        guard quietStartHour != quietEndHour else { return false }
        let hour = calendar.component(.hour, from: date)
        if quietStartHour > quietEndHour {
            return hour >= quietStartHour || hour < quietEndHour
        } else {
            return hour >= quietStartHour && hour < quietEndHour
        }
    }

    var quietHoursDescription: String {
        "\(Self.formatHour(quietStartHour))–\(Self.formatHour(quietEndHour))"
    }

    static func formatHour(_ hour: Int) -> String {
        let clamped = ((hour % 24) + 24) % 24
        var components = DateComponents()
        components.year = 2026
        components.month = 1
        components.day = 1
        components.hour = clamped
        components.minute = 0
        let date = Calendar.current.date(from: components) ?? .now
        return date.formatted(.dateTime.hour(.defaultDigits(amPM: .abbreviated)))
    }
}

struct ReminderRecord: Codable, Identifiable, Equatable, Sendable {
    var id: String
    var fireDate: Date
    var title: String
    var body: String
    var reason: String
    var category: String

    var notificationIdentifier: String {
        ReminderRules.identifierPrefix + id
    }

    var categoryLabel: String {
        switch category {
        case "meal_timing": "Meal timing"
        case "sugar": "Sugar"
        case "sodium": "Sodium"
        case "hydration": "Hydration"
        case "caffeine": "Caffeine"
        case "protein": "Protein"
        case "fiber": "Fiber"
        case "micronutrients": "Vitamins & minerals"
        case "workout_recovery": "Recovery"
        case "sleep_energy": "Sleep & energy"
        default: "Balance"
        }
    }

    var categorySymbol: String {
        switch category {
        case "meal_timing": "fork.knife"
        case "sugar": "chart.line.uptrend.xyaxis"
        case "sodium": "gauge.with.dots.needle.67percent"
        case "hydration": "drop"
        case "caffeine": "cup.and.saucer"
        case "protein": "bolt"
        case "fiber": "leaf"
        case "micronutrients": "pills"
        case "workout_recovery": "figure.run"
        case "sleep_energy": "moon.zzz"
        default: "scalemass"
        }
    }
}

private struct PersistedReminderState: Codable {
    var preferences = ReminderPreferences()
    var summary = ""
    var scheduled: [ReminderRecord] = []
    var history: [ReminderRecord] = []
    var lastPlannedAt: Date?
    var lastPlannedSignature: String?
}

enum NotificationScheduler {
    static func validate(
        draft: ChatGPTClient.ReminderDraft,
        preferences: ReminderPreferences,
        now: Date = .now,
        calendar: Calendar = .current
    ) -> [ReminderRecord] {
        let earliest = now.addingTimeInterval(TimeInterval(ReminderRules.minimumLeadMinutes * 60))
        let latest = now.addingTimeInterval(TimeInterval(ReminderRules.horizonHours * 3600))
        let minimumSpacing = TimeInterval(ReminderRules.minimumSpacingMinutes * 60)

        let candidates: [(Date, ChatGPTClient.ReminderDraft.Item)] = draft.notifications.compactMap { item in
            let title = item.title.trimmingCharacters(in: .whitespacesAndNewlines)
            let body = item.body.trimmingCharacters(in: .whitespacesAndNewlines)
            guard !title.isEmpty, !body.isEmpty,
                  let date = parseLocalDate(item.fireDate, timeZone: calendar.timeZone),
                  date >= earliest,
                  date <= latest,
                  !preferences.isInQuietHours(date, calendar: calendar)
            else { return nil }
            return (date, item)
        }.sorted { $0.0 < $1.0 }

        var accepted: [ReminderRecord] = []
        var countsByDay: [Date: Int] = [:]

        for (date, item) in candidates {
            guard accepted.count < ReminderRules.maxTotal else { break }
            if let last = accepted.last, date.timeIntervalSince(last.fireDate) < minimumSpacing {
                continue
            }
            let day = calendar.startOfDay(for: date)
            let dayCount = countsByDay[day, default: 0]
            guard dayCount < ReminderRules.maxPerDay else { continue }
            countsByDay[day] = dayCount + 1
            accepted.append(
                ReminderRecord(
                    id: UUID().uuidString,
                    fireDate: date,
                    title: String(item.title.trimmingCharacters(in: .whitespacesAndNewlines).prefix(80)),
                    body: String(item.body.trimmingCharacters(in: .whitespacesAndNewlines).prefix(280)),
                    reason: item.reason.trimmingCharacters(in: .whitespacesAndNewlines),
                    category: item.category
                )
            )
        }
        return accepted
    }

    private static func parseLocalDate(_ string: String, timeZone: TimeZone) -> Date? {
        let trimmed = string.trimmingCharacters(in: .whitespacesAndNewlines)
        let formatter = DateFormatter()
        formatter.locale = Locale(identifier: "en_US_POSIX")
        formatter.timeZone = timeZone
        for format in ["yyyy-MM-dd HH:mm", "yyyy-MM-dd'T'HH:mm", "yyyy-MM-dd HH:mm:ss", "yyyy-MM-dd'T'HH:mm:ss"] {
            formatter.dateFormat = format
            if let date = formatter.date(from: trimmed) { return date }
        }
        let iso = ISO8601DateFormatter()
        iso.formatOptions = [.withInternetDateTime, .withFractionalSeconds]
        if let date = iso.date(from: trimmed) { return date }
        iso.formatOptions = [.withInternetDateTime]
        return iso.date(from: trimmed)
    }

    static func sync(_ reminders: [ReminderRecord]) async {
        let center = UNUserNotificationCenter.current()
        let pending = await center.pendingNotificationRequests()
        let toRemove = pending.map(\.identifier).filter { $0.hasPrefix(ReminderRules.identifierPrefix) }
        if !toRemove.isEmpty {
            center.removePendingNotificationRequests(withIdentifiers: toRemove)
        }

        let calendar = Calendar.current
        for reminder in reminders where reminder.fireDate > .now {
            let content = UNMutableNotificationContent()
            content.title = reminder.title
            content.body = reminder.body
            content.sound = .default
            content.interruptionLevel = .active
            content.threadIdentifier = "eats.coach"

            let components = calendar.dateComponents([.year, .month, .day, .hour, .minute], from: reminder.fireDate)
            let trigger = UNCalendarNotificationTrigger(dateMatching: components, repeats: false)
            let request = UNNotificationRequest(identifier: reminder.notificationIdentifier, content: content, trigger: trigger)
            try? await center.add(request)
        }
    }

    static func remove(identifier: String) {
        UNUserNotificationCenter.current().removePendingNotificationRequests(withIdentifiers: [identifier])
    }

    static func cancelAll() async {
        let center = UNUserNotificationCenter.current()
        let pending = await center.pendingNotificationRequests()
        let managed = pending.map(\.identifier).filter { $0.hasPrefix(ReminderRules.identifierPrefix) }
        if !managed.isEmpty {
            center.removePendingNotificationRequests(withIdentifiers: managed)
        }
    }

    static func pendingManagedIdentifiers() async -> Set<String> {
        let pending = await UNUserNotificationCenter.current().pendingNotificationRequests()
        return Set(pending.map(\.identifier).filter { $0.hasPrefix(ReminderRules.identifierPrefix) })
    }
}

@Observable
final class ReminderCoordinator {
    var preferences: ReminderPreferences {
        didSet {
            if preferences != oldValue { persist() }
        }
    }
    private(set) var summary: String
    private(set) var scheduled: [ReminderRecord]
    private(set) var history: [ReminderRecord]
    private(set) var lastPlannedAt: Date?
    private var lastPlannedSignature: String?

    private(set) var isPlanning = false
    private(set) var isRequestingPermissions = false
    var lastError: String?
    private(set) var notificationStatus: UNAuthorizationStatus = .notDetermined
    private(set) var needsHealthPrompt = false
    private(set) var lastProfile: HealthProfile?

    private var debounceTask: Task<Void, Never>?
    private let file = URL.documentsDirectory.appending(path: "reminders.json")

    var isAuthorizedForNotifications: Bool {
        notificationStatus == .authorized || notificationStatus == .provisional || notificationStatus == .ephemeral
    }

    var upcoming: [ReminderRecord] {
        scheduled.filter { $0.fireDate > .now }.sorted { $0.fireDate < $1.fireDate }
    }

    init() {
        if let data = try? Data(contentsOf: file),
           let state = try? JSONDecoder().decode(PersistedReminderState.self, from: data) {
            preferences = state.preferences
            summary = state.summary
            scheduled = state.scheduled
            history = state.history
            lastPlannedAt = state.lastPlannedAt
            lastPlannedSignature = state.lastPlannedSignature
        } else {
            preferences = ReminderPreferences()
            summary = ""
            scheduled = []
            history = []
            lastPlannedAt = nil
            lastPlannedSignature = nil
        }
        pruneHistoryAndPast()
    }

    func refreshStatus(entries: [Entry] = [], readProfilePreview: Bool = false) async {
        let settings = await UNUserNotificationCenter.current().notificationSettings()
        notificationStatus = settings.authorizationStatus
        needsHealthPrompt = await Health.needsFullAuthorizationPrompt()

        // Reconcile against actually pending notifications
        let pendingIDs = await NotificationScheduler.pendingManagedIdentifiers()
        let now = Date.now
        let newlyFired = scheduled.filter { $0.fireDate <= now }
        if !newlyFired.isEmpty {
            appendHistory(newlyFired)
        }
        scheduled = scheduled.filter { $0.fireDate > now && pendingIDs.contains($0.notificationIdentifier) }
        pruneHistoryAndPast()
        persist()

        if readProfilePreview {
            lastProfile = await Health.readProfile(recentEntries: entries)
        }
    }

    func connectHealthOnly(entries: [Entry]) async {
        isRequestingPermissions = true
        lastError = nil
        defer { isRequestingPermissions = false }
        do {
            try await Health.requestFullAccess()
            needsHealthPrompt = await Health.needsFullAuthorizationPrompt()
            lastProfile = await Health.readProfile(recentEntries: entries)
        } catch {
            lastError = error.localizedDescription
        }
    }

    func setEnabled(_ enabled: Bool, account: ChatGPTAccount, log: FoodLog) async {
        if !enabled {
            preferences.isEnabled = false
            debounceTask?.cancel()
            scheduled = []
            summary = ""
            lastError = nil
            persist()
            await NotificationScheduler.cancelAll()
            BGTaskScheduler.shared.cancel(taskRequestWithIdentifier: ReminderRules.refreshTaskIdentifier)
            return
        }

        isRequestingPermissions = true
        lastError = nil
        defer { isRequestingPermissions = false }

        do {
            let center = UNUserNotificationCenter.current()
            _ = try await center.requestAuthorization(options: [.alert, .sound, .badge])
        } catch {
            lastError = error.localizedDescription
        }

        let settings = await UNUserNotificationCenter.current().notificationSettings()
        notificationStatus = settings.authorizationStatus

        do {
            try await Health.requestFullAccess()
        } catch {
            lastError = error.localizedDescription
        }
        needsHealthPrompt = await Health.needsFullAuthorizationPrompt()

        guard isAuthorizedForNotifications else {
            preferences.isEnabled = false
            lastError = "Allow notifications in iOS Settings to enable smart reminders."
            persist()
            return
        }

        preferences.isEnabled = true
        persist()
        scheduleBackgroundRefresh()

        if account.isSignedIn {
            await planNow(account: account, log: log)
        } else {
            lastProfile = await Health.readProfile(recentEntries: log.entries)
        }
    }

    func scheduleDebouncedReplan(account: ChatGPTAccount, log: FoodLog) {
        guard preferences.isEnabled else { return }
        debounceTask?.cancel()
        debounceTask = Task {
            try? await Task.sleep(for: .seconds(1.5))
            guard !Task.isCancelled else { return }
            await planIfNeeded(account: account, log: log, foodChanged: true)
        }
    }

    func planIfNeeded(account: ChatGPTAccount, log: FoodLog, foodChanged: Bool = false) async {
        await refreshStatus()
        guard preferences.isEnabled, account.isSignedIn, isAuthorizedForNotifications, !isPlanning else { return }

        let sig = signature(for: log.entries)
        let stale: Bool
        if let lastPlannedAt {
            stale = Date.now.timeIntervalSince(lastPlannedAt) >= ReminderRules.staleInterval
        } else {
            stale = true
        }
        let signatureChanged = foodChanged || sig != lastPlannedSignature
        let emptySchedule = upcoming.isEmpty

        guard stale || signatureChanged || emptySchedule else { return }
        await planNow(account: account, log: log)
    }

    func planNow(account: ChatGPTAccount, log: FoodLog) async {
        guard account.isSignedIn, !isPlanning else { return }
        isPlanning = true
        lastError = nil
        defer { isPlanning = false }

        let now = Date.now
        let profile = await Health.readProfile(recentEntries: log.entries)
        lastProfile = profile

        if !isAuthorizedForNotifications {
            let settings = await UNUserNotificationCenter.current().notificationSettings()
            notificationStatus = settings.authorizationStatus
            guard isAuthorizedForNotifications else {
                lastError = "Notifications are turned off for Eats. Allow them in iOS Settings."
                return
            }
        }

        do {
            let draft = try await ChatGPTClient(account: account).planReminders(
                profile: profile,
                recentEntries: log.entries,
                preferences: preferences,
                recentHistory: history,
                now: now
            )
            let accepted = NotificationScheduler.validate(
                draft: draft,
                preferences: preferences,
                now: now
            )
            // Keep already-past items in history for deduplication on future replans
            appendHistory(scheduled.filter { $0.fireDate <= now })
            await NotificationScheduler.sync(accepted)
            scheduled = accepted
            summary = draft.summary.trimmingCharacters(in: .whitespacesAndNewlines)
            lastPlannedAt = now
            lastPlannedSignature = signature(for: log.entries)
            pruneHistoryAndPast()
            persist()
            scheduleBackgroundRefresh()
        } catch {
            lastError = error.localizedDescription
        }
    }

    func delete(_ record: ReminderRecord) {
        NotificationScheduler.remove(identifier: record.notificationIdentifier)
        scheduled.removeAll { $0.id == record.id }
        appendHistory([record])
        persist()
    }

    func handleSignOut() async {
        preferences.isEnabled = false
        scheduled = []
        summary = ""
        lastPlannedAt = nil
        lastPlannedSignature = nil
        lastError = nil
        debounceTask?.cancel()
        persist()
        await NotificationScheduler.cancelAll()
        BGTaskScheduler.shared.cancel(taskRequestWithIdentifier: ReminderRules.refreshTaskIdentifier)
    }

    func scheduleBackgroundRefresh() {
        guard preferences.isEnabled else { return }
        let request = BGAppRefreshTaskRequest(identifier: ReminderRules.refreshTaskIdentifier)
        request.earliestBeginDate = Date(timeIntervalSinceNow: 2 * 3600)
        try? BGTaskScheduler.shared.submit(request)
    }

    private func signature(for entries: [Entry]) -> String {
        let recent = entries.sorted { $0.eatenAt > $1.eatenAt }.prefix(20)
        let parts = recent.map { entry in
            "\(entry.id.uuidString)|\(Int(entry.eatenAt.timeIntervalSince1970))|\(entry.servings)|\(Int(entry.calories.rounded()))"
        }
        return "\(entries.count):\(parts.joined(separator: ";"))|\(preferences.quietStartHour)-\(preferences.quietEndHour)|\(preferences.goalsNote)"
    }

    private func appendHistory(_ items: [ReminderRecord]) {
        for item in items where !history.contains(where: { $0.title == item.title && abs($0.fireDate.timeIntervalSince(item.fireDate)) < 1800 }) {
            history.append(item)
        }
    }

    private func pruneHistoryAndPast() {
        let cutoff = Date.now.addingTimeInterval(-48 * 3600)
        history = history.filter { $0.fireDate >= cutoff }.sorted { $0.fireDate < $1.fireDate }
        if history.count > 30 {
            history = Array(history.suffix(30))
        }
    }

    private func persist() {
        let state = PersistedReminderState(
            preferences: preferences,
            summary: summary,
            scheduled: scheduled,
            history: history,
            lastPlannedAt: lastPlannedAt,
            lastPlannedSignature: lastPlannedSignature
        )
        try? JSONEncoder().encode(state).write(to: file, options: .atomic)
    }
}
