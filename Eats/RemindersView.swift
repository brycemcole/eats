import SwiftUI

struct RemindersView: View {
    @Environment(ChatGPTAccount.self) private var account
    @Environment(FoodLog.self) private var log
    @Environment(ReminderCoordinator.self) private var reminders
    @Environment(\.dismiss) private var dismiss
    @Environment(\.openURL) private var openURL

    var showsCloseButton = false
    @State private var showingSignIn = false

    var body: some View {
        @Bindable var reminders = reminders
        Form {
            Section {
                Toggle(
                    "Smart Reminders",
                    isOn: Binding(
                        get: { reminders.preferences.isEnabled },
                        set: { enabled in
                            Task { await reminders.setEnabled(enabled, account: account, log: log) }
                        }
                    )
                )
                .disabled(reminders.isRequestingPermissions)

                if reminders.notificationStatus == .denied {
                    Button("Open Notification Settings") {
                        if let url = URL(string: UIApplication.openSettingsURLString) {
                            openURL(url)
                        }
                    }
                }
                if reminders.needsHealthPrompt {
                    Button {
                        Task { await reminders.connectHealthOnly(entries: log.entries) }
                    } label: {
                        HStack {
                            Text("Grant Full Health Access")
                            Spacer()
                            if reminders.isRequestingPermissions {
                                ProgressView().controlSize(.small)
                            }
                        }
                    }
                    .disabled(reminders.isRequestingPermissions)
                }
                if let error = reminders.lastError {
                    Label(error, systemImage: "exclamationmark.triangle")
                        .font(.subheadline)
                        .foregroundStyle(.orange)
                }
            } footer: {
                Text("When Eats opens or your log changes, ChatGPT schedules a few reminders from your Health profile—at least \(ReminderRules.minimumLeadMinutes) minutes out, spaced apart, and never during quiet hours.")
            }

            if reminders.preferences.isEnabled {
                Section("Plan") {
                    if !account.isSignedIn {
                        Button("Sign in with ChatGPT") { showingSignIn = true }
                    } else {
                        Button {
                            Task { await reminders.planNow(account: account, log: log) }
                        } label: {
                            HStack {
                                Text(reminders.isPlanning ? "Updating Plan…" : "Refresh Plan")
                                Spacer()
                                if reminders.isPlanning {
                                    ProgressView().controlSize(.small)
                                }
                            }
                        }
                        .disabled(reminders.isPlanning)
                    }
                    if !reminders.summary.isEmpty {
                        Text(reminders.summary)
                            .font(.subheadline)
                            .foregroundStyle(.secondary)
                    }
                    if let lastPlannedAt = reminders.lastPlannedAt {
                        LabeledContent("Updated", value: lastPlannedAt.formatted(.relative(presentation: .named)))
                    }
                }

                Section {
                    if reminders.upcoming.isEmpty {
                        Text(reminders.isPlanning ? "Scheduling reminders…" : "No upcoming reminders yet.")
                            .foregroundStyle(.secondary)
                    } else {
                        ForEach(reminders.upcoming) { item in
                            reminderRow(item)
                                .swipeActions {
                                    Button("Cancel", systemImage: "trash", role: .destructive) {
                                        reminders.delete(item)
                                    }
                                }
                        }
                    }
                } header: {
                    Text("Upcoming")
                }

                Section {
                    Picker("Quiet hours start", selection: $reminders.preferences.quietStartHour) {
                        ForEach(0..<24, id: \.self) { hour in
                            Text(ReminderPreferences.formatHour(hour)).tag(hour)
                        }
                    }
                    Picker("Quiet hours end", selection: $reminders.preferences.quietEndHour) {
                        ForEach(0..<24, id: \.self) { hour in
                            Text(ReminderPreferences.formatHour(hour)).tag(hour)
                        }
                    }
                    TextField("Goals & schedule (optional)", text: $reminders.preferences.goalsNote, axis: .vertical)
                        .lineLimit(1...4)
                } header: {
                    Text("Schedule")
                } footer: {
                    Text("For example: \"Higher protein, less afternoon sugar, lunch around 12:30.\" Changes apply on the next refresh.")
                }
            }

            Section {
                if let profile = reminders.lastProfile, !profile.displayMetrics.isEmpty {
                    ForEach(Array(profile.displayMetrics.enumerated()), id: \.offset) { _, metric in
                        LabeledContent(metric.label, value: metric.value)
                    }
                } else {
                    Text("No Health readings loaded yet.")
                        .foregroundStyle(.secondary)
                }
            } header: {
                Text("Health Profile")
            } footer: {
                Text("Eats requests read access to body measurements, activity, workouts, sleep, vitals, blood glucose, daylight, symptoms, mood, and all \(NutrientField.all.count) nutrition types.")
            }
        }
        .navigationTitle("Reminders")
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            if showsCloseButton {
                ToolbarItem(placement: .confirmationAction) {
                    Button(role: .close) { dismiss() }
                }
            }
        }
        .sheet(isPresented: $showingSignIn) { ChatGPTSignInView() }
        .task {
            await reminders.refreshStatus(entries: log.entries, readProfilePreview: true)
        }
    }

    private func reminderRow(_ item: ReminderRecord) -> some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack(alignment: .firstTextBaseline) {
                Label(item.categoryLabel, systemImage: item.categorySymbol)
                    .font(.caption.weight(.medium))
                    .foregroundStyle(.secondary)
                Spacer()
                Text(formatFireDate(item.fireDate))
                    .font(.caption)
                    .monospacedDigit()
                    .foregroundStyle(.secondary)
            }
            Text(item.title)
                .font(.headline)
            Text(item.body)
                .font(.subheadline)
            if !item.reason.isEmpty {
                Text(item.reason)
                    .font(.footnote)
                    .foregroundStyle(.secondary)
            }
        }
        .padding(.vertical, 2)
    }

    private func formatFireDate(_ date: Date) -> String {
        let calendar = Calendar.current
        if calendar.isDateInToday(date) {
            return "Today, \(date.formatted(date: .omitted, time: .shortened))"
        } else if calendar.isDateInTomorrow(date) {
            return "Tomorrow, \(date.formatted(date: .omitted, time: .shortened))"
        } else {
            return date.formatted(.dateTime.weekday(.abbreviated).hour().minute())
        }
    }
}
