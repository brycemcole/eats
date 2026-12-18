import SwiftUI

struct EntryView: View {
    @Environment(FoodLog.self) private var log
    @Environment(\.dismiss) private var dismiss
    @State var entry: Entry
    @State private var original: Entry?

    var body: some View {
        NavigationStack {
            Form {
                Section {
                    Stepper(value: $entry.servings, in: 0.25...50, step: 0.25) {
                        LabeledContent("Servings", value: entry.servings.formatted())
                    }
                    DatePicker("Eaten", selection: $entry.eatenAt, in: ...Date.now)
                } footer: {
                    Text([entry.serving, entry.note].filter { !$0.isEmpty }.joined(separator: ". "))
                }
                Section("Nutrition") {
                    amount("Calories", \.calories, "cal")
                    amount("Protein", \.protein, "g")
                    amount("Carbs", \.carbs, "g")
                    amount("Sugar", \.sugar, "g")
                    amount("Fiber", \.fiber, "g")
                    amount("Fat", \.fat, "g")
                    amount("Saturated fat", \.saturatedFat, "g")
                    amount("Sodium", \.sodium, "mg")
                    amount("Cholesterol", \.cholesterol, "mg")
                }
                Section("Source") {
                    if let url = URL(string: entry.sourceURL), url.scheme?.hasPrefix("http") == true {
                        Link(entry.sourceTitle.isEmpty ? url.host() ?? entry.sourceURL : entry.sourceTitle, destination: url)
                    } else {
                        Text("Estimate").foregroundStyle(.secondary)
                    }
                }
                Section {
                    if !entry.inHealth {
                        Button("Add to Health") {
                            log.update(entry)
                            dismiss()
                        }
                    }
                    Button("Delete", role: .destructive) {
                        log.delete(entry)
                        dismiss()
                    }
                }
            }
            .navigationTitle(entry.title)
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button(role: .cancel) { dismiss() }
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button(role: .confirm) {
                        if entry != original { log.update(entry) }
                        dismiss()
                    }
                }
            }
            .onAppear { original = original ?? entry }
        }
    }

    private func amount(_ label: String, _ path: KeyPath<Nutrients, Double>, _ unit: String) -> some View {
        let value = entry.perServing[keyPath: path] * entry.servings
        return LabeledContent(label, value: "\(value.formatted(.number.precision(.fractionLength(0...1)))) \(unit)")
    }
}
