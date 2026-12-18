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
                    ForEach(NutrientField.core, id: \.key) { field in
                        nutrientRow(field)
                    }
                    ForEach(NutrientField.extra.filter { value(for: $0) > 0 }, id: \.key) { field in
                        nutrientRow(field)
                    }
                }
                let vitamins = NutrientField.vitamins.filter { value(for: $0) > 0 }
                if !vitamins.isEmpty {
                    Section("Vitamins") {
                        ForEach(vitamins, id: \.key) { field in
                            nutrientRow(field)
                        }
                    }
                }
                let minerals = NutrientField.minerals.filter { value(for: $0) > 0 }
                if !minerals.isEmpty {
                    Section("Minerals") {
                        ForEach(minerals, id: \.key) { field in
                            nutrientRow(field)
                        }
                    }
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

    private func value(for field: NutrientField) -> Double {
        entry.perServing[keyPath: field.path] * entry.servings
    }

    private func nutrientRow(_ field: NutrientField) -> some View {
        LabeledContent(field.label, value: field.format(value(for: field)))
    }
}
