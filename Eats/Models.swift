import Foundation
import HealthKit

enum NutrientGroup {
    case core
    case extra
    case vitamin
    case mineral
}

struct NutrientField: Sendable {
    let key: String
    let label: String
    let unitLabel: String
    let group: NutrientGroup
    let identifier: HKQuantityTypeIdentifier
    let unit: HKUnit
    let path: WritableKeyPath<Nutrients, Double>

    var schemaDescription: String { unitLabel }

    func format(_ value: Double) -> String {
        let formatted: String
        if value >= 100 {
            formatted = value.formatted(.number.precision(.fractionLength(0)))
        } else if value >= 1 {
            formatted = value.formatted(.number.precision(.fractionLength(0...1)))
        } else if value >= 0.01 {
            formatted = value.formatted(.number.precision(.fractionLength(0...2)))
        } else {
            formatted = value.formatted(.number.precision(.fractionLength(0...3)))
        }
        return "\(formatted) \(unitLabel)"
    }

    static let all: [NutrientField] = [
        // Core
        .init(key: "calories", label: "Calories", unitLabel: "cal", group: .core, identifier: .dietaryEnergyConsumed, unit: .kilocalorie(), path: \.calories),
        .init(key: "protein", label: "Protein", unitLabel: "g", group: .core, identifier: .dietaryProtein, unit: .gram(), path: \.protein),
        .init(key: "carbs", label: "Carbs", unitLabel: "g", group: .core, identifier: .dietaryCarbohydrates, unit: .gram(), path: \.carbs),
        .init(key: "sugar", label: "Sugar", unitLabel: "g", group: .core, identifier: .dietarySugar, unit: .gram(), path: \.sugar),
        .init(key: "fiber", label: "Fiber", unitLabel: "g", group: .core, identifier: .dietaryFiber, unit: .gram(), path: \.fiber),
        .init(key: "fat", label: "Fat", unitLabel: "g", group: .core, identifier: .dietaryFatTotal, unit: .gram(), path: \.fat),
        .init(key: "saturatedFat", label: "Saturated fat", unitLabel: "g", group: .core, identifier: .dietaryFatSaturated, unit: .gram(), path: \.saturatedFat),
        .init(key: "sodium", label: "Sodium", unitLabel: "mg", group: .core, identifier: .dietarySodium, unit: .gramUnit(with: .milli), path: \.sodium),
        .init(key: "cholesterol", label: "Cholesterol", unitLabel: "mg", group: .core, identifier: .dietaryCholesterol, unit: .gramUnit(with: .milli), path: \.cholesterol),

        // Additional fats, hydration, caffeine
        .init(key: "monounsaturatedFat", label: "Monounsaturated fat", unitLabel: "g", group: .extra, identifier: .dietaryFatMonounsaturated, unit: .gram(), path: \.monounsaturatedFat),
        .init(key: "polyunsaturatedFat", label: "Polyunsaturated fat", unitLabel: "g", group: .extra, identifier: .dietaryFatPolyunsaturated, unit: .gram(), path: \.polyunsaturatedFat),
        .init(key: "water", label: "Water", unitLabel: "mL", group: .extra, identifier: .dietaryWater, unit: .literUnit(with: .milli), path: \.water),
        .init(key: "caffeine", label: "Caffeine", unitLabel: "mg", group: .extra, identifier: .dietaryCaffeine, unit: .gramUnit(with: .milli), path: \.caffeine),

        // Vitamins
        .init(key: "vitaminA", label: "Vitamin A", unitLabel: "mcg", group: .vitamin, identifier: .dietaryVitaminA, unit: .gramUnit(with: .micro), path: \.vitaminA),
        .init(key: "thiamin", label: "Thiamin (B1)", unitLabel: "mg", group: .vitamin, identifier: .dietaryThiamin, unit: .gramUnit(with: .milli), path: \.thiamin),
        .init(key: "riboflavin", label: "Riboflavin (B2)", unitLabel: "mg", group: .vitamin, identifier: .dietaryRiboflavin, unit: .gramUnit(with: .milli), path: \.riboflavin),
        .init(key: "niacin", label: "Niacin (B3)", unitLabel: "mg", group: .vitamin, identifier: .dietaryNiacin, unit: .gramUnit(with: .milli), path: \.niacin),
        .init(key: "pantothenicAcid", label: "Pantothenic acid (B5)", unitLabel: "mg", group: .vitamin, identifier: .dietaryPantothenicAcid, unit: .gramUnit(with: .milli), path: \.pantothenicAcid),
        .init(key: "vitaminB6", label: "Vitamin B6", unitLabel: "mg", group: .vitamin, identifier: .dietaryVitaminB6, unit: .gramUnit(with: .milli), path: \.vitaminB6),
        .init(key: "biotin", label: "Biotin (B7)", unitLabel: "mcg", group: .vitamin, identifier: .dietaryBiotin, unit: .gramUnit(with: .micro), path: \.biotin),
        .init(key: "folate", label: "Folate (B9)", unitLabel: "mcg", group: .vitamin, identifier: .dietaryFolate, unit: .gramUnit(with: .micro), path: \.folate),
        .init(key: "vitaminB12", label: "Vitamin B12", unitLabel: "mcg", group: .vitamin, identifier: .dietaryVitaminB12, unit: .gramUnit(with: .micro), path: \.vitaminB12),
        .init(key: "vitaminC", label: "Vitamin C", unitLabel: "mg", group: .vitamin, identifier: .dietaryVitaminC, unit: .gramUnit(with: .milli), path: \.vitaminC),
        .init(key: "vitaminD", label: "Vitamin D", unitLabel: "mcg", group: .vitamin, identifier: .dietaryVitaminD, unit: .gramUnit(with: .micro), path: \.vitaminD),
        .init(key: "vitaminE", label: "Vitamin E", unitLabel: "mg", group: .vitamin, identifier: .dietaryVitaminE, unit: .gramUnit(with: .milli), path: \.vitaminE),
        .init(key: "vitaminK", label: "Vitamin K", unitLabel: "mcg", group: .vitamin, identifier: .dietaryVitaminK, unit: .gramUnit(with: .micro), path: \.vitaminK),

        // Minerals & electrolytes
        .init(key: "calcium", label: "Calcium", unitLabel: "mg", group: .mineral, identifier: .dietaryCalcium, unit: .gramUnit(with: .milli), path: \.calcium),
        .init(key: "chloride", label: "Chloride", unitLabel: "mg", group: .mineral, identifier: .dietaryChloride, unit: .gramUnit(with: .milli), path: \.chloride),
        .init(key: "chromium", label: "Chromium", unitLabel: "mcg", group: .mineral, identifier: .dietaryChromium, unit: .gramUnit(with: .micro), path: \.chromium),
        .init(key: "copper", label: "Copper", unitLabel: "mg", group: .mineral, identifier: .dietaryCopper, unit: .gramUnit(with: .milli), path: \.copper),
        .init(key: "iodine", label: "Iodine", unitLabel: "mcg", group: .mineral, identifier: .dietaryIodine, unit: .gramUnit(with: .micro), path: \.iodine),
        .init(key: "iron", label: "Iron", unitLabel: "mg", group: .mineral, identifier: .dietaryIron, unit: .gramUnit(with: .milli), path: \.iron),
        .init(key: "magnesium", label: "Magnesium", unitLabel: "mg", group: .mineral, identifier: .dietaryMagnesium, unit: .gramUnit(with: .milli), path: \.magnesium),
        .init(key: "manganese", label: "Manganese", unitLabel: "mg", group: .mineral, identifier: .dietaryManganese, unit: .gramUnit(with: .milli), path: \.manganese),
        .init(key: "molybdenum", label: "Molybdenum", unitLabel: "mcg", group: .mineral, identifier: .dietaryMolybdenum, unit: .gramUnit(with: .micro), path: \.molybdenum),
        .init(key: "phosphorus", label: "Phosphorus", unitLabel: "mg", group: .mineral, identifier: .dietaryPhosphorus, unit: .gramUnit(with: .milli), path: \.phosphorus),
        .init(key: "potassium", label: "Potassium", unitLabel: "mg", group: .mineral, identifier: .dietaryPotassium, unit: .gramUnit(with: .milli), path: \.potassium),
        .init(key: "selenium", label: "Selenium", unitLabel: "mcg", group: .mineral, identifier: .dietarySelenium, unit: .gramUnit(with: .micro), path: \.selenium),
        .init(key: "zinc", label: "Zinc", unitLabel: "mg", group: .mineral, identifier: .dietaryZinc, unit: .gramUnit(with: .milli), path: \.zinc),
    ]

    static let core = all.filter { $0.group == .core }
    static let extra = all.filter { $0.group == .extra }
    static let vitamins = all.filter { $0.group == .vitamin }
    static let minerals = all.filter { $0.group == .mineral }
    static let micronutrients = all.filter { $0.group == .vitamin || $0.group == .mineral }
}

struct Nutrients: Codable, Equatable, Sendable {
    var calories: Double = 0
    var protein: Double = 0
    var carbs: Double = 0
    var fat: Double = 0
    var saturatedFat: Double = 0
    var monounsaturatedFat: Double = 0
    var polyunsaturatedFat: Double = 0
    var fiber: Double = 0
    var sugar: Double = 0
    var sodium: Double = 0
    var cholesterol: Double = 0
    var water: Double = 0
    var caffeine: Double = 0

    // Vitamins
    var vitaminA: Double = 0
    var thiamin: Double = 0
    var riboflavin: Double = 0
    var niacin: Double = 0
    var pantothenicAcid: Double = 0
    var vitaminB6: Double = 0
    var biotin: Double = 0
    var folate: Double = 0
    var vitaminB12: Double = 0
    var vitaminC: Double = 0
    var vitaminD: Double = 0
    var vitaminE: Double = 0
    var vitaminK: Double = 0

    // Minerals & electrolytes
    var calcium: Double = 0
    var chloride: Double = 0
    var chromium: Double = 0
    var copper: Double = 0
    var iodine: Double = 0
    var iron: Double = 0
    var magnesium: Double = 0
    var manganese: Double = 0
    var molybdenum: Double = 0
    var phosphorus: Double = 0
    var potassium: Double = 0
    var selenium: Double = 0
    var zinc: Double = 0

    init() {}

    init(from decoder: any Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        func value(_ key: CodingKeys) throws -> Double {
            try container.decodeIfPresent(Double.self, forKey: key) ?? 0
        }
        calories = try value(.calories)
        protein = try value(.protein)
        carbs = try value(.carbs)
        fat = try value(.fat)
        saturatedFat = try value(.saturatedFat)
        monounsaturatedFat = try value(.monounsaturatedFat)
        polyunsaturatedFat = try value(.polyunsaturatedFat)
        fiber = try value(.fiber)
        sugar = try value(.sugar)
        sodium = try value(.sodium)
        cholesterol = try value(.cholesterol)
        water = try value(.water)
        caffeine = try value(.caffeine)
        vitaminA = try value(.vitaminA)
        thiamin = try value(.thiamin)
        riboflavin = try value(.riboflavin)
        niacin = try value(.niacin)
        pantothenicAcid = try value(.pantothenicAcid)
        vitaminB6 = try value(.vitaminB6)
        biotin = try value(.biotin)
        folate = try value(.folate)
        vitaminB12 = try value(.vitaminB12)
        vitaminC = try value(.vitaminC)
        vitaminD = try value(.vitaminD)
        vitaminE = try value(.vitaminE)
        vitaminK = try value(.vitaminK)
        calcium = try value(.calcium)
        chloride = try value(.chloride)
        chromium = try value(.chromium)
        copper = try value(.copper)
        iodine = try value(.iodine)
        iron = try value(.iron)
        magnesium = try value(.magnesium)
        manganese = try value(.manganese)
        molybdenum = try value(.molybdenum)
        phosphorus = try value(.phosphorus)
        potassium = try value(.potassium)
        selenium = try value(.selenium)
        zinc = try value(.zinc)
    }

    func scaled(by factor: Double) -> Nutrients {
        var copy = Nutrients()
        for field in NutrientField.all {
            copy[keyPath: field.path] = max(0, self[keyPath: field.path] * factor)
        }
        return copy
    }

    var notableMicronutrientSummary: String {
        NutrientField.micronutrients.compactMap { field in
            let value = self[keyPath: field.path]
            guard value > 0 else { return nil }
            return "\(field.label) \(field.format(value))"
        }.joined(separator: ", ")
    }
}

struct Entry: Codable, Identifiable, Equatable, Sendable {
    static let currentNutrientsVersion = 2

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
    var nutrientsVersion = Entry.currentNutrientsVersion

    init(
        id: UUID = UUID(),
        name: String,
        brand: String,
        serving: String,
        servings: Double = 1,
        perServing: Nutrients,
        eatenAt: Date,
        note: String,
        sourceTitle: String,
        sourceURL: String,
        inHealth: Bool = false,
        nutrientsVersion: Int = Entry.currentNutrientsVersion
    ) {
        self.id = id
        self.name = name
        self.brand = brand
        self.serving = serving
        self.servings = servings
        self.perServing = perServing
        self.eatenAt = eatenAt
        self.note = note
        self.sourceTitle = sourceTitle
        self.sourceURL = sourceURL
        self.inHealth = inHealth
        self.nutrientsVersion = nutrientsVersion
    }

    init(from decoder: any Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        id = try container.decodeIfPresent(UUID.self, forKey: .id) ?? UUID()
        name = try container.decode(String.self, forKey: .name)
        brand = try container.decode(String.self, forKey: .brand)
        serving = try container.decode(String.self, forKey: .serving)
        servings = try container.decodeIfPresent(Double.self, forKey: .servings) ?? 1
        perServing = try container.decode(Nutrients.self, forKey: .perServing)
        eatenAt = try container.decode(Date.self, forKey: .eatenAt)
        note = try container.decode(String.self, forKey: .note)
        sourceTitle = try container.decode(String.self, forKey: .sourceTitle)
        sourceURL = try container.decode(String.self, forKey: .sourceURL)
        inHealth = try container.decodeIfPresent(Bool.self, forKey: .inHealth) ?? false
        nutrientsVersion = try container.decodeIfPresent(Int.self, forKey: .nutrientsVersion) ?? 1
    }

    var needsNutrientBackfill: Bool {
        nutrientsVersion < Self.currentNutrientsVersion
    }

    var calories: Double { perServing.calories * servings }
    var protein: Double { perServing.protein * servings }
    var carbs: Double { perServing.carbs * servings }
    var fat: Double { perServing.fat * servings }
    var totalNutrients: Nutrients { perServing.scaled(by: servings) }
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
    private(set) var isReprocessing = false
    private(set) var reprocessCompleted = 0
    private(set) var reprocessTotal = 0
    private(set) var reprocessCurrentTitle = ""
    var reprocessError: String?
    var healthError: String?
    var onEntriesChanged: (() -> Void)?

    private var reprocessTask: Task<Void, Never>?
    private let file = URL.documentsDirectory.appending(path: "entries.json")

    var missingNutrientsCount: Int {
        entries.filter(\.needsNutrientBackfill).count
    }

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
                onEntriesChanged?()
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
        Task {
            await sync(entry)
            onEntriesChanged?()
        }
    }

    func delete(_ entry: Entry) {
        entries.removeAll { $0.id == entry.id }
        save()
        Task {
            do { try await Health.remove(entry.id) }
            catch { healthError = "Removed here, but it may still be in Health. \(error.localizedDescription)" }
            onEntriesChanged?()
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

    func reprocessEntries(includeAll: Bool = false, account: ChatGPTAccount) {
        guard !isReprocessing else { return }
        let targets = entries
            .filter { includeAll || $0.needsNutrientBackfill }
            .sorted { $0.eatenAt > $1.eatenAt }
        guard !targets.isEmpty else { return }

        isReprocessing = true
        reprocessCompleted = 0
        reprocessTotal = targets.count
        reprocessCurrentTitle = ""
        reprocessError = nil

        let client = ChatGPTClient(account: account)
        reprocessTask = Task {
            var didUpdateAny = false
            for target in targets {
                if Task.isCancelled { break }
                reprocessCurrentTitle = target.title
                do {
                    let result = try await client.backfillNutrients(for: target)
                    if Task.isCancelled { break }
                    if let index = entries.firstIndex(where: { $0.id == target.id }) {
                        var updated = entries[index]
                        updated.perServing = result.perServing
                        if !result.sourceTitle.isEmpty { updated.sourceTitle = result.sourceTitle }
                        if !result.sourceURL.isEmpty { updated.sourceURL = result.sourceURL }
                        updated.nutrientsVersion = Entry.currentNutrientsVersion
                        entries[index] = updated
                        save()
                        await sync(updated)
                        didUpdateAny = true
                    }
                    reprocessCompleted += 1
                } catch is CancellationError {
                    break
                } catch {
                    reprocessError = "Stopped on \(target.title): \(error.localizedDescription)"
                    break
                }
            }
            isReprocessing = false
            reprocessCurrentTitle = ""
            reprocessTask = nil
            if didUpdateAny { onEntriesChanged?() }
        }
    }

    func cancelReprocess() {
        reprocessTask?.cancel()
    }

    private func save() {
        try? JSONEncoder().encode(entries).write(to: file, options: .atomic)
    }
}
