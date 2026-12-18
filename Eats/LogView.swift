import SwiftUI

struct LogView: View {
    @Environment(ChatGPTAccount.self) private var account
    @Environment(FoodLog.self) private var log
    @Environment(ReminderCoordinator.self) private var reminders
    @State private var text = ""
    @State private var editing: Entry?
    @State private var showingReminders = false
    @State private var showingSettings = false
    @State private var showingSignIn = false
    @FocusState private var typing: Bool

    var body: some View {
        NavigationStack {
            List {
                if let error = log.healthError {
                    Label(error, systemImage: "exclamationmark.triangle")
                        .font(.subheadline)
                        .foregroundStyle(.orange)
                }
                if !log.pending.isEmpty {
                    Section {
                        ForEach(log.pending) { pendingRow($0) }
                    }
                }
                ForEach(log.days, id: \.day) { day in
                    Section {
                        ForEach(day.entries) { entry in
                            Button { editing = entry } label: { row(entry) }
                                .foregroundStyle(.primary)
                                .swipeActions {
                                    Button("Delete", systemImage: "trash", role: .destructive) { log.delete(entry) }
                                }
                        }
                    } header: {
                        header(day.day, day.entries)
                    }
                }
            }
            .overlay {
                if log.entries.isEmpty && log.pending.isEmpty {
                    ContentUnavailableView {
                        Label("Nothing logged yet", systemImage: "fork.knife")
                    } description: {
                        Text("Type what you ate, like “2 slices of Domino’s cheese pizza” or “a burrito bowl yesterday for lunch”.")
                    }
                }
            }
            .scrollDismissesKeyboard(.interactively)
            .navigationTitle("Eats")
            .toolbar {
                ToolbarItemGroup(placement: .topBarTrailing) {
                    Button(
                        "Reminders",
                        systemImage: reminders.upcoming.isEmpty ? "bell" : "bell.badge"
                    ) {
                        showingReminders = true
                    }
                    Button("Settings", systemImage: "gearshape") { showingSettings = true }
                }
            }
            .safeAreaBar(edge: .bottom) { composer }
            .sheet(item: $editing) { EntryView(entry: $0) }
            .sheet(isPresented: $showingReminders) {
                NavigationStack {
                    RemindersView(showsCloseButton: true)
                }
            }
            .sheet(isPresented: $showingSettings) { SettingsView() }
            .sheet(isPresented: $showingSignIn) { ChatGPTSignInView() }
        }
    }

    private var composer: some View {
        HStack(alignment: .bottom, spacing: 8) {
            if account.isSignedIn {
                TextField("What did you eat?", text: $text, axis: .vertical)
                    .lineLimit(1...4)
                    .focused($typing)
                    .padding(.horizontal, 18)
                    .padding(.vertical, 13)
                    .glassEffect(.regular.interactive(), in: .rect(cornerRadius: 24))
                Button("Add", systemImage: "arrow.up", action: send)
                    .labelStyle(.iconOnly)
                    .font(.headline)
                    .buttonStyle(.glassProminent)
                    .buttonBorderShape(.circle)
                    .controlSize(.large)
                    .disabled(text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
            } else {
                Button { showingSignIn = true } label: {
                    Text("Sign in with ChatGPT").font(.headline).frame(maxWidth: .infinity)
                }
                .buttonStyle(.glassProminent)
                .controlSize(.extraLarge)
            }
        }
        .padding(.horizontal)
        .padding(.bottom, 8)
    }

    private func send() {
        let note = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !note.isEmpty else { return }
        text = ""
        typing = false
        log.add(note, account: account)
    }

    private func pendingRow(_ lookup: PendingLookup) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack {
                Text(lookup.text)
                Spacer()
                if lookup.error == nil {
                    ProgressView().accessibilityLabel("Looking up nutrition")
                }
            }
            if let error = lookup.error {
                Text(error).font(.subheadline).foregroundStyle(.orange)
                HStack(spacing: 20) {
                    Button("Try Again") { log.retry(lookup.id, account: account) }
                    Button("Discard", role: .destructive) { log.dismiss(lookup.id) }
                }
                .buttonStyle(.borderless)
            }
        }
        .swipeActions {
            Button("Cancel", systemImage: "xmark", role: .destructive) { log.dismiss(lookup.id) }
        }
    }

    private func row(_ entry: Entry) -> some View {
        HStack(alignment: .firstTextBaseline) {
            VStack(alignment: .leading, spacing: 3) {
                Text(entry.title)
                Text("\(entry.servings.formatted()) × \(entry.serving)")
                    .font(.subheadline)
                    .foregroundStyle(.secondary)
                if !entry.inHealth {
                    Text("Not in Health yet")
                        .font(.footnote)
                        .foregroundStyle(.orange)
                }
            }
            Spacer()
            Text("\(Int(entry.calories.rounded())) cal")
                .monospacedDigit()
                .foregroundStyle(.secondary)
        }
        .contentShape(.rect)
    }

    private func header(_ day: Date, _ entries: [Entry]) -> some View {
        let calories = entries.reduce(0) { $0 + $1.calories }
        let protein = entries.reduce(0) { $0 + $1.protein }
        let carbs = entries.reduce(0) { $0 + $1.carbs }
        let fat = entries.reduce(0) { $0 + $1.fat }
        let calendar = Calendar.current
        let name = calendar.isDateInToday(day) ? "Today"
            : calendar.isDateInYesterday(day) ? "Yesterday"
            : day.formatted(.dateTime.weekday(.wide).month().day())
        return VStack(alignment: .leading, spacing: 2) {
            HStack {
                Text(name)
                Spacer()
                Text("\(Int(calories.rounded())) cal").monospacedDigit()
            }
            .font(.headline)
            .foregroundStyle(.primary)
            Text("Protein \(Int(protein.rounded())) g · Carbs \(Int(carbs.rounded())) g · Fat \(Int(fat.rounded())) g")
                .font(.footnote)
                .monospacedDigit()
        }
        .textCase(nil)
    }
}
