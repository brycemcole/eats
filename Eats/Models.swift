import Foundation

struct Nutrients: Codable, Equatable {
    var calories: Double
    var protein: Double
    var carbs: Double
    var fat: Double
    var saturatedFat: Double
    var fiber: Double
    var sugar: Double
    var sodium: Double
    var cholesterol: Double
}

struct Entry: Codable, Identifiable, Equatable {
    var id = UUID()
    var name: String
    var brand: String
    var serving: String
    var servings: Double = 1
    var perServing: Nutrients
    var eatenAt: Date
    var note: String
    var sourceTitle: String
    var sourceURL: String
    var inHealth = false

    var calories: Double { perServing.calories * servings }
    var protein: Double { perServing.protein * servings }
    var carbs: Double { perServing.carbs * servings }
    var fat: Double { perServing.fat * servings }
    var title: String { brand.isEmpty || name.localizedCaseInsensitiveContains(brand) ? name : "\(brand) \(name)" }
}

struct PendingLookup: Identifiable {
    let id = UUID()
    let text: String
    var error: String?
}

@Observable
final class FoodLog {
    private(set) var entries: [Entry] = []
    private(set) var pending: [PendingLookup] = []
    var healthError: String?

    private let file = URL.documentsDirectory.appending(path: "entries.json")

    init() {
        guard let data = try? Data(contentsOf: file) else { return }
        do {
            entries = try JSONDecoder().decode([Entry].self, from: data)
        } catch {
            try? FileManager.default.moveItem(at: file, to: file.appendingPathExtension("unreadable"))
        }
    }

    var days: [(day: Date, entries: [Entry])] {
        Dictionary(grouping: entries) { Calendar.current.startOfDay(for: $0.eatenAt) }
            .map { (day: $0.key, entries: $0.value.sorted { $0.eatenAt > $1.eatenAt }) }
            .sorted { $0.day > $1.day }
    }

    func add(_ text: String, account: ChatGPTAccount) {
        let lookup = PendingLookup(text: text)
        pending.append(lookup)
        run(lookup.id, account: account)
    }

    func retry(_ id: UUID, account: ChatGPTAccount) {
        guard let index = pending.firstIndex(where: { $0.id == id }) else { return }
        pending[index].error = nil
        run(id, account: account)
    }

    func dismiss(_ id: UUID) {
        pending.removeAll { $0.id == id }
    }

    private func run(_ id: UUID, account: ChatGPTAccount) {
        guard let text = pending.first(where: { $0.id == id })?.text else { return }
        let recent = Array(entries.sorted { $0.eatenAt > $1.eatenAt }.prefix(30))
        Task {
            do {
                let found = try await ChatGPTClient(account: account).lookUp(text, recent: recent)
                guard pending.contains(where: { $0.id == id }) else { return }
                pending.removeAll { $0.id == id }
                entries.append(contentsOf: found)
                save()
                for entry in found { await sync(entry) }
            } catch {
                if let index = pending.firstIndex(where: { $0.id == id }) {
                    pending[index].error = error.localizedDescription
                }
            }
        }
    }

    func update(_ entry: Entry) {
        guard let index = entries.firstIndex(where: { $0.id == entry.id }) else { return }
        entries[index] = entry
        save()
        Task { await sync(entry) }
    }

    func delete(_ entry: Entry) {
        entries.removeAll { $0.id == entry.id }
        save()
        Task {
            do { try await Health.remove(entry.id) }
            catch { healthError = "Removed here, but it may still be in Health. \(error.localizedDescription)" }
        }
    }

    func sync(_ entry: Entry) async {
        var saved = false
        do {
            try await Health.save(entry)
            saved = true
            healthError = nil
        } catch {
            healthError = error.localizedDescription
        }
        guard let index = entries.firstIndex(where: { $0.id == entry.id }) else {
            try? await Health.remove(entry.id)
            return
        }
        entries[index].inHealth = saved
        save()
    }

    private func save() {
        try? JSONEncoder().encode(entries).write(to: file, options: .atomic)
    }
}
