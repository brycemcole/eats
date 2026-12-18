import SwiftUI

struct LogView: View {
    @Environment(ChatGPTAccount.self) private var account
    @Environment(FoodLog.self) private var log
    @Environment(ReminderCoordinator.self) private var reminders
    @Environment(\.colorScheme) private var colorScheme
    @Environment(\.scenePhase) private var scenePhase
    @State private var text = ""
    @State private var voice = VoiceInput()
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
            .sensoryFeedback(.impact(weight: .light), trigger: voice.isRecording)
            .onChange(of: scenePhase) { _, phase in
                if phase != .active, voice.isRecording { voice.stop() }
            }
            .onDisappear {
                if voice.isRecording || voice.isStarting { voice.stop() }
            }
            #if DEBUG
            .onAppear {
                if ProcessInfo.processInfo.arguments.contains("--preview-filled") {
                    text = "1 medium navel orange"
                }
            }
            #endif
        }
    }

    private var canSend: Bool {
        !text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
    }

    private var composer: some View {
        VStack(alignment: .leading, spacing: 6) {
            if let error = voice.errorMessage {
                Label(error, systemImage: "exclamationmark.triangle")
                    .font(.footnote)
                    .foregroundStyle(.orange)
                    .padding(.horizontal, 8)
            }
            HStack(alignment: .bottom, spacing: 8) {
                #if DEBUG
                let showComposer = account.isSignedIn || ProcessInfo.processInfo.arguments.contains("--preview-composer")
                #else
                let showComposer = account.isSignedIn
                #endif
                if showComposer {
                    voiceButton
                    TextField(voice.isRecording ? "Listening…" : "What did you eat?", text: $text, axis: .vertical)
                        .lineLimit(1...4)
                        .focused($typing)
                        .frame(minHeight: 22)
                        .padding(.horizontal, 16)
                        .padding(.vertical, 12)
                        .glassEffect(.regular.interactive(), in: .rect(cornerRadius: 24))
                    sendButton
                } else {
                    Button { showingSignIn = true } label: {
                        Text("Sign in with ChatGPT").font(.headline).frame(maxWidth: .infinity)
                    }
                    .buttonStyle(.glassProminent)
                    .controlSize(.extraLarge)
                }
            }
        }
        .padding(.horizontal)
        .padding(.bottom, 8)
    }

    private var voiceButton: some View {
        Button {
            typing = false
            Task {
                await voice.toggle(text: text) { updated in
                    text = updated
                }
            }
        } label: {
            Group {
                if voice.isStarting {
                    ProgressView()
                        .tint(colorScheme == .light ? .black : .white)
                } else {
                    Image(systemName: voice.isRecording ? "stop.fill" : "mic.fill")
                        .font(.system(size: 17, weight: .semibold))
                        .foregroundStyle(voice.isRecording ? .white : (colorScheme == .light ? .black : .white))
                        .contentTransition(.symbolEffect(.replace))
                }
            }
            .frame(width: 46, height: 46)
            .circleSurface(fill: voice.isRecording ? .red : nil)
        }
        .buttonStyle(.plain)
        .accessibilityLabel(voice.isRecording ? "Stop recording" : "Dictate meal")
    }

    private var sendButton: some View {
        Button(action: send) {
            Image(systemName: "arrow.up")
                .font(.system(size: 17, weight: .bold))
                .foregroundStyle(sendGlyphColor)
                .frame(width: 46, height: 46)
                .circleSurface(fill: canSend ? brandOrange : nil)
        }
        .buttonStyle(.plain)
        .disabled(!canSend)
        .accessibilityLabel("Add meal")
    }

    private var brandOrange: Color {
        colorScheme == .light
            ? Color(red: 0.78, green: 0.34, blue: 0.13)
            : Color(red: 1.0, green: 0.55, blue: 0.30)
    }

    private var sendGlyphColor: Color {
        if canSend {
            return .black
        }
        return colorScheme == .light ? .black.opacity(0.45) : .white.opacity(0.45)
    }

    private func send() {
        if voice.isRecording || voice.isStarting { voice.stop() }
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

private extension View {
    /// Solid circle when a fill is given (glass would wash it out), otherwise interactive glass.
    @ViewBuilder
    func circleSurface(fill: Color?) -> some View {
        if let fill {
            background(fill, in: .circle)
                .contentShape(.circle)
        } else {
            glassEffect(.regular.interactive(), in: .circle)
        }
    }
}
