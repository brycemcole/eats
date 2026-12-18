import HealthKit

enum HealthError: LocalizedError {
    case unavailable
    case denied

    var errorDescription: String? {
        switch self {
        case .unavailable: "Health isn't available on this device."
        case .denied: "Eats can't write to Health. Allow it in Health → Sharing → Apps → Eats."
        }
    }
}

struct HealthProfile: Sendable {
    struct WorkoutSummary: Sendable {
        let name: String
        let endDate: Date
        let durationMinutes: Double
        let calories: Double?
    }

    struct SleepNight: Sendable {
        let bedtime: Date
        let wakeTime: Date
        let totalMinutes: Double
        let remMinutes: Double
        let deepMinutes: Double
        let coreMinutes: Double
    }

    struct GlucoseStats: Sendable {
        let latest: Double
        let latestDate: Date
        let todayAverage: Double?
        let todayMin: Double?
        let todayMax: Double?
        let todayCount: Int
        let weekAverage: Double?
        let weekMin: Double?
        let weekMax: Double?
    }

    struct MoodEntry: Sendable {
        let date: Date
        let kind: String
        let valence: Double
        let labels: [String]
        let associations: [String]
    }

    struct SymptomEntry: Sendable {
        let name: String
        let severity: String
        let date: Date
    }

    struct ActivityRings: Sendable {
        let activeEnergy: Double
        let activeEnergyGoal: Double
        let exerciseMinutes: Double
        let exerciseGoal: Double
        let standHours: Double
        let standGoal: Double
    }

    var fetchedAt = Date.now

    // Demographics
    var age: Int?
    var biologicalSex: String?
    var wheelchairUse: String?
    var activityMoveMode: String?

    // Body measurements
    var weightKg: Double?
    var weightChange30dKg: Double?
    var heightCm: Double?
    var bodyFatPercent: Double?
    var leanBodyMassKg: Double?
    var bmi: Double?
    var waistCm: Double?

    // Activity & energy
    var activeEnergyToday: Double?
    var activeEnergy7dAvg: Double?
    var basalEnergyToday: Double?
    var basalEnergy7dAvg: Double?
    var stepsToday: Double?
    var steps7dAvg: Double?
    var distanceWalkRunKmToday: Double?
    var distanceCyclingKmToday: Double?
    var distanceSwimmingKmToday: Double?
    var exerciseMinutesToday: Double?
    var exerciseMinutes7dAvg: Double?
    var moveMinutesToday: Double?
    var standMinutesToday: Double?
    var flightsToday: Double?
    var activityRings: ActivityRings?
    var recentWorkouts: [WorkoutSummary] = []

    // Heart, vitals & recovery
    var restingHeartRate: Double?
    var restingHeartRate7dAvg: Double?
    var hrvMs: Double?
    var hrv7dAvg: Double?
    var latestHeartRate: Double?
    var walkingHeartRateAvg: Double?
    var heartRateRecovery: Double?
    var vo2Max: Double?
    var oxygenSaturationPercent: Double?
    var respiratoryRate: Double?
    var bloodPressureSystolic: Double?
    var bloodPressureDiastolic: Double?
    var bodyTempC: Double?
    var wristTempC: Double?

    // Metabolic & lifestyle
    var glucose: GlucoseStats?
    var insulinToday: Double?
    var insulin7dTotal: Double?
    var alcoholToday: Double?
    var alcohol7dTotal: Double?
    var bacPercent: Double?
    var daylightMinutesToday: Double?
    var daylightMinutes7dAvg: Double?
    var uvExposureLatest: Double?

    // Sleep & wellbeing
    var lastSleep: SleepNight?
    var sleep7dAvgMinutes: Double?
    var mindfulMinutes7d: Double?
    var recentMoods: [MoodEntry] = []
    var recentSymptoms: [SymptomEntry] = []

    // Nutrition from HealthKit (all 39 dietary types)
    var nutritionToday = Nutrients()
    var nutritionYesterday = Nutrients()
    var nutrition7dAvg = Nutrients()
    var hasAnyHealthNutrition = false

    var estimatedBMR: Double? {
        guard let weightKg, let heightCm, let age else { return nil }
        let base = 10 * weightKg + 6.25 * heightCm - 5 * Double(age)
        switch biologicalSex {
        case "male": return base + 5
        case "female": return base - 161
        default: return base - 78
        }
    }

    var estimatedDailyBurnToday: Double? {
        let basal = basalEnergyToday ?? basalEnergy7dAvg ?? estimatedBMR
        guard let basal else { return nil }
        return basal + (activeEnergyToday ?? 0)
    }

    var displayMetrics: [(label: String, value: String)] {
        var rows: [(String, String)] = []
        if let age {
            rows.append(("Age", "\(age)"))
        }
        if let biologicalSex {
            rows.append(("Sex", biologicalSex.capitalized))
        }
        if let weightKg {
            rows.append(("Weight", formatWeight(weightKg)))
        }
        if let heightCm {
            rows.append(("Height", formatHeight(heightCm)))
        }
        if let bmi {
            rows.append(("BMI", bmi.formatted(.number.precision(.fractionLength(1)))))
        }
        if let bodyFatPercent {
            rows.append(("Body fat", "\(bodyFatPercent.formatted(.number.precision(.fractionLength(1))))%"))
        }
        if let activeEnergyToday {
            rows.append(("Active energy today", "\(Int(activeEnergyToday.rounded())) kcal"))
        }
        if let basal = basalEnergyToday ?? basalEnergy7dAvg {
            rows.append(("Basal energy", "\(Int(basal.rounded())) kcal"))
        }
        if let stepsToday {
            rows.append(("Steps today", Int(stepsToday.rounded()).formatted()))
        }
        if let exerciseMinutesToday, exerciseMinutesToday > 0 {
            rows.append(("Exercise today", "\(Int(exerciseMinutesToday.rounded())) min"))
        }
        if let lastSleep {
            rows.append(("Sleep last night", formatDuration(lastSleep.totalMinutes)))
        }
        if let restingHeartRate {
            rows.append(("Resting heart rate", "\(Int(restingHeartRate.rounded())) bpm"))
        }
        if let hrvMs {
            rows.append(("HRV", "\(Int(hrvMs.rounded())) ms"))
        }
        if let glucose {
            rows.append(("Blood glucose", "\(Int(glucose.latest.rounded())) mg/dL"))
        }
        if let sys = bloodPressureSystolic, let dia = bloodPressureDiastolic {
            rows.append(("Blood pressure", "\(Int(sys.rounded()))/\(Int(dia.rounded())) mmHg"))
        }
        if let daylightMinutesToday, daylightMinutesToday > 0 {
            rows.append(("Daylight today", "\(Int(daylightMinutesToday.rounded())) min"))
        }
        if nutritionToday.water > 0 {
            rows.append(("Water today", NutrientField.all.first { $0.key == "water" }!.format(nutritionToday.water)))
        }
        if nutritionToday.caffeine > 0 {
            rows.append(("Caffeine today", NutrientField.all.first { $0.key == "caffeine" }!.format(nutritionToday.caffeine)))
        }
        let nonZeroNutrients = NutrientField.all.filter { nutritionToday[keyPath: $0.path] > 0 }.count
        if nonZeroNutrients > 0 {
            rows.append(("Tracked nutrients today", "\(nonZeroNutrients) of \(NutrientField.all.count)"))
        }
        return rows
    }

    func promptDescription(recentEntries: [Entry], now: Date = .now) -> String {
        let stamp = DateFormatter()
        stamp.locale = Locale(identifier: "en_US_POSIX")
        stamp.dateFormat = "yyyy-MM-dd HH:mm"

        var lines: [String] = []

        // Profile & body
        var demo: [String] = []
        if let age { demo.append("age \(age)") }
        if let biologicalSex { demo.append("sex \(biologicalSex)") }
        if let wheelchairUse, wheelchairUse != "no" { demo.append("wheelchair \(wheelchairUse)") }
        if let activityMoveMode { demo.append("move mode \(activityMoveMode)") }
        if !demo.isEmpty { lines.append("Profile: " + demo.joined(separator: ", ")) }

        var body: [String] = []
        if let weightKg {
            var s = "weight \(formatWeight(weightKg))"
            if let delta = weightChange30dKg, abs(delta) >= 0.2 {
                let sign = delta > 0 ? "+" : ""
                s += " (\(sign)\(formatWeightDelta(delta)) over 30d)"
            }
            body.append(s)
        }
        if let heightCm { body.append("height \(formatHeight(heightCm))") }
        if let bmi { body.append("BMI \(bmi.formatted(.number.precision(.fractionLength(1))))") }
        if let bodyFatPercent { body.append("body fat \(bodyFatPercent.formatted(.number.precision(.fractionLength(1))))%") }
        if let leanBodyMassKg { body.append("lean mass \(formatWeight(leanBodyMassKg))") }
        if let waistCm { body.append("waist \(waistCm.formatted(.number.precision(.fractionLength(0...1)))) cm") }
        if let bmr = estimatedBMR { body.append("est BMR \(Int(bmr.rounded())) kcal/day") }
        if !body.isEmpty { lines.append("Body: " + body.joined(separator: ", ")) }

        // Activity & energy
        var activity: [String] = []
        if let v = activeEnergyToday {
            activity.append("active kcal today \(Int(v.rounded()))" + avgSuffix(activeEnergy7dAvg, unit: " kcal"))
        }
        if let v = basalEnergyToday {
            activity.append("basal kcal today \(Int(v.rounded()))" + avgSuffix(basalEnergy7dAvg, unit: " kcal"))
        }
        if let est = estimatedDailyBurnToday {
            activity.append("total burn so far/est \(Int(est.rounded())) kcal")
        }
        if let v = stepsToday {
            activity.append("steps today \(Int(v.rounded()))" + avgSuffix(steps7dAvg, unit: ""))
        }
        if let v = distanceWalkRunKmToday, v > 0 { activity.append("walk/run \(formatDistance(v))") }
        if let v = distanceCyclingKmToday, v > 0 { activity.append("cycling \(formatDistance(v))") }
        if let v = distanceSwimmingKmToday, v > 0 { activity.append("swimming \(formatDistance(v))") }
        if let v = exerciseMinutesToday {
            activity.append("exercise today \(Int(v.rounded())) min" + avgSuffix(exerciseMinutes7dAvg, unit: " min"))
        }
        if let v = moveMinutesToday, v > 0 { activity.append("move \(Int(v.rounded())) min") }
        if let v = standMinutesToday, v > 0 { activity.append("stand \(Int(v.rounded())) min") }
        if let v = flightsToday, v > 0 { activity.append("flights \(Int(v.rounded()))") }
        if let rings = activityRings {
            activity.append("rings: move \(Int(rings.activeEnergy))/\(Int(rings.activeEnergyGoal)) kcal, exercise \(Int(rings.exerciseMinutes))/\(Int(rings.exerciseGoal)) min, stand \(Int(rings.standHours))/\(Int(rings.standGoal)) hr")
        }
        if !activity.isEmpty { lines.append("Activity: " + activity.joined(separator: "; ")) }

        if !recentWorkouts.isEmpty {
            let workoutLines = recentWorkouts.prefix(8).map { w in
                let hoursAgo = max(0, now.timeIntervalSince(w.endDate) / 3600)
                let when = hoursAgo < 1 ? "\(Int(hoursAgo * 60))m ago"
                    : hoursAgo < 36 ? "\(hoursAgo.formatted(.number.precision(.fractionLength(0...1))))h ago"
                    : stamp.string(from: w.endDate)
                let kcal = w.calories.map { ", \(Int($0.rounded())) kcal" } ?? ""
                return "  - \(w.name), \(Int(w.durationMinutes.rounded())) min\(kcal), ended \(when)"
            }
            lines.append("Recent workouts:\n" + workoutLines.joined(separator: "\n"))
        }

        // Sleep & recovery
        var sleepParts: [String] = []
        if let s = lastSleep {
            var detail = "last night \(formatDuration(s.totalMinutes)) (\(stamp.string(from: s.bedtime)) to \(stamp.string(from: s.wakeTime)))"
            var stages: [String] = []
            if s.deepMinutes > 0 { stages.append("deep \(formatDuration(s.deepMinutes))") }
            if s.remMinutes > 0 { stages.append("REM \(formatDuration(s.remMinutes))") }
            if s.coreMinutes > 0 { stages.append("core \(formatDuration(s.coreMinutes))") }
            if !stages.isEmpty { detail += " [" + stages.joined(separator: ", ") + "]" }
            sleepParts.append(detail)
        }
        if let avg = sleep7dAvgMinutes {
            sleepParts.append("7d avg \(formatDuration(avg))")
        }
        if !sleepParts.isEmpty { lines.append("Sleep: " + sleepParts.joined(separator: "; ")) }

        var vitals: [String] = []
        if let v = restingHeartRate {
            vitals.append("resting HR \(Int(v.rounded())) bpm" + avgSuffix(restingHeartRate7dAvg, unit: " bpm"))
        }
        if let v = hrvMs {
            vitals.append("HRV \(Int(v.rounded())) ms" + avgSuffix(hrv7dAvg, unit: " ms"))
        }
        if let v = latestHeartRate { vitals.append("latest HR \(Int(v.rounded())) bpm") }
        if let v = walkingHeartRateAvg { vitals.append("walking HR avg \(Int(v.rounded())) bpm") }
        if let v = heartRateRecovery { vitals.append("HR recovery \(Int(v.rounded())) bpm") }
        if let v = vo2Max { vitals.append("VO2 max \(v.formatted(.number.precision(.fractionLength(1))))") }
        if let v = oxygenSaturationPercent { vitals.append("SpO2 \(v.formatted(.number.precision(.fractionLength(0...1))))%") }
        if let v = respiratoryRate { vitals.append("resp rate \(v.formatted(.number.precision(.fractionLength(1))))/min") }
        if let sys = bloodPressureSystolic, let dia = bloodPressureDiastolic {
            vitals.append("BP \(Int(sys.rounded()))/\(Int(dia.rounded())) mmHg")
        }
        if let v = bodyTempC { vitals.append("body temp \(formatTemp(v))") }
        if let v = wristTempC { vitals.append("wrist temp \(formatTemp(v))") }
        if !vitals.isEmpty { lines.append("Vitals & recovery: " + vitals.joined(separator: ", ")) }

        // Metabolic & lifestyle
        var meta: [String] = []
        if let g = glucose {
            var s = "blood glucose latest \(Int(g.latest.rounded())) mg/dL at \(stamp.string(from: g.latestDate))"
            if g.todayCount > 0, let avg = g.todayAverage, let lo = g.todayMin, let hi = g.todayMax {
                s += " (today n=\(g.todayCount), avg \(Int(avg.rounded())), range \(Int(lo.rounded()))-\(Int(hi.rounded())))"
            }
            if let avg = g.weekAverage, let lo = g.weekMin, let hi = g.weekMax {
                s += " (7d avg \(Int(avg.rounded())), range \(Int(lo.rounded()))-\(Int(hi.rounded())))"
            }
            meta.append(s)
        }
        if let v = insulinToday, v > 0 { meta.append("insulin today \(v.formatted(.number.precision(.fractionLength(0...1)))) IU") }
        if let v = insulin7dTotal, v > 0 { meta.append("insulin 7d \(v.formatted(.number.precision(.fractionLength(0...1)))) IU") }
        if let v = alcoholToday, v > 0 { meta.append("alcoholic drinks today \(v.formatted(.number.precision(.fractionLength(0...1))))") }
        if let v = alcohol7dTotal, v > 0 { meta.append("alcoholic drinks 7d \(v.formatted(.number.precision(.fractionLength(0...1))))") }
        if let v = bacPercent, v > 0 { meta.append("latest BAC \(v.formatted(.number.precision(.fractionLength(3))))%") }
        if let v = daylightMinutesToday {
            meta.append("daylight today \(Int(v.rounded())) min" + avgSuffix(daylightMinutes7dAvg, unit: " min"))
        }
        if let v = uvExposureLatest, v > 0 { meta.append("latest UV \(v.formatted(.number.precision(.fractionLength(0...1))))") }
        if let v = mindfulMinutes7d, v > 0 { meta.append("mindful 7d \(Int(v.rounded())) min") }
        if !meta.isEmpty { lines.append("Metabolic & lifestyle: " + meta.joined(separator: "; ")) }

        if !recentMoods.isEmpty {
            let moodLines = recentMoods.prefix(6).map { m in
                let labelText = m.labels.isEmpty ? "" : " [\(m.labels.joined(separator: ", "))]"
                let assocText = m.associations.isEmpty ? "" : " (\(m.associations.joined(separator: ", ")))"
                return "  - \(stamp.string(from: m.date)): \(m.kind), valence \(m.valence.formatted(.number.precision(.fractionLength(2))))\(labelText)\(assocText)"
            }
            lines.append("Recent state of mind:\n" + moodLines.joined(separator: "\n"))
        }

        if !recentSymptoms.isEmpty {
            let symLines = recentSymptoms.prefix(10).map { s in
                "  - \(stamp.string(from: s.date)): \(s.name) (\(s.severity))"
            }
            lines.append("Recent nutrition-related symptoms:\n" + symLines.joined(separator: "\n"))
        }

        // HealthKit nutrition totals (includes Eats synced entries + other Health apps)
        let todayNutr = formatNonZeroNutrients(nutritionToday)
        if !todayNutr.isEmpty {
            lines.append("HealthKit nutrition today: " + todayNutr)
        } else {
            lines.append("HealthKit nutrition today: none recorded")
        }
        let yesterdayNutr = formatNonZeroNutrients(nutritionYesterday)
        if !yesterdayNutr.isEmpty {
            lines.append("HealthKit nutrition yesterday: " + yesterdayNutr)
        }
        let avgNutr = formatNonZeroNutrients(nutrition7dAvg)
        if !avgNutr.isEmpty {
            lines.append("HealthKit nutrition 7d daily avg: " + avgNutr)
        }

        // Zero micronutrients notice when user has logged food today
        if nutritionToday.calories > 0 {
            let missingMicros = NutrientField.micronutrients.filter { nutritionToday[keyPath: $0.path] <= 0 && nutrition7dAvg[keyPath: $0.path] <= 0 }.map(\.label)
            if !missingMicros.isEmpty && missingMicros.count <= 20 {
                lines.append("Micronutrients with 0 logged across last 7d (may simply be missing on older labels or low intake): " + missingMicros.joined(separator: ", "))
            }
        }

        // Recent Eats log entries (exact timing & foods)
        let cutoff = now.addingTimeInterval(-3 * 86_400)
        let recent = recentEntries.filter { $0.eatenAt >= cutoff }.sorted { $0.eatenAt > $1.eatenAt }
        if !recent.isEmpty {
            let entryLines = recent.prefix(20).map { entry -> String in
                let total = entry.totalNutrients
                let syncNote = entry.inHealth ? "" : " [NOT YET IN HEALTH]"
                let hoursAgo = max(0, now.timeIntervalSince(entry.eatenAt) / 3600)
                let rel = hoursAgo < 1 ? "\(Int(hoursAgo * 60))m ago" : "\(hoursAgo.formatted(.number.precision(.fractionLength(0...1))))h ago"
                var details = "\(Int(total.calories.rounded())) kcal, P \(Int(total.protein.rounded()))g, C \(Int(total.carbs.rounded()))g, sugar \(Int(total.sugar.rounded()))g, fiber \(Int(total.fiber.rounded()))g, F \(Int(total.fat.rounded()))g, Na \(Int(total.sodium.rounded()))mg"
                if total.caffeine > 0 { details += ", caffeine \(Int(total.caffeine.rounded()))mg" }
                if total.water > 0 { details += ", water \(Int(total.water.rounded()))mL" }
                return "  - \(stamp.string(from: entry.eatenAt)) (\(rel)) | \(entry.title)\(syncNote) | \(details)"
            }
            lines.append("Meals logged in Eats (last 3 days, newest first):\n" + entryLines.joined(separator: "\n"))
        } else {
            lines.append("Meals logged in Eats (last 3 days): none")
        }

        return lines.joined(separator: "\n")
    }

    private func formatNonZeroNutrients(_ n: Nutrients) -> String {
        NutrientField.all.compactMap { field in
            let v = n[keyPath: field.path]
            guard v > 0 else { return nil }
            return "\(field.label) \(field.format(v))"
        }.joined(separator: ", ")
    }

    private func avgSuffix(_ avg: Double?, unit: String) -> String {
        guard let avg else { return "" }
        return " (7d avg \(Int(avg.rounded()))\(unit))"
    }

    private func formatWeight(_ kg: Double) -> String {
        if Locale.current.measurementSystem == .us {
            return "\((kg * 2.20462).formatted(.number.precision(.fractionLength(1)))) lb"
        }
        return "\(kg.formatted(.number.precision(.fractionLength(1)))) kg"
    }

    private func formatWeightDelta(_ deltaKg: Double) -> String {
        if Locale.current.measurementSystem == .us {
            return "\((deltaKg * 2.20462).formatted(.number.precision(.fractionLength(1)))) lb"
        }
        return "\(deltaKg.formatted(.number.precision(.fractionLength(1)))) kg"
    }

    private func formatHeight(_ cm: Double) -> String {
        if Locale.current.measurementSystem == .us {
            let totalInches = cm / 2.54
            let feet = Int(totalInches / 12)
            let inches = Int((totalInches - Double(feet * 12)).rounded())
            return inches == 12 ? "\(feet + 1)'0\"" : "\(feet)'\(inches)\""
        }
        return "\(Int(cm.rounded())) cm"
    }

    private func formatDistance(_ km: Double) -> String {
        if Locale.current.measurementSystem == .us {
            return "\((km * 0.621371).formatted(.number.precision(.fractionLength(1)))) mi"
        }
        return "\(km.formatted(.number.precision(.fractionLength(1)))) km"
    }

    private func formatTemp(_ celsius: Double) -> String {
        if Locale.current.measurementSystem == .us {
            return "\((celsius * 9 / 5 + 32).formatted(.number.precision(.fractionLength(1)))) °F"
        }
        return "\(celsius.formatted(.number.precision(.fractionLength(1)))) °C"
    }

    private func formatDuration(_ minutes: Double) -> String {
        let total = Int(minutes.rounded())
        let h = total / 60
        let m = total % 60
        if h == 0 { return "\(m)m" }
        if m == 0 { return "\(h)h" }
        return "\(h)h \(m)m"
    }
}

enum Health {
    private static let store = HKHealthStore()
    private static let food = HKCorrelationType(.food)

    private static let dietaryWriteTypes: Set<HKSampleType> = Set(
        NutrientField.all.map { HKQuantityType($0.identifier) }
    )

    private static let symptomIdentifiers: [(HKCategoryTypeIdentifier, String)] = [
        (.appetiteChanges, "Appetite changes"),
        (.fatigue, "Fatigue"),
        (.headache, "Headache"),
        (.nausea, "Nausea"),
        (.bloating, "Bloating"),
        (.heartburn, "Heartburn"),
        (.abdominalCramps, "Abdominal cramps"),
        (.constipation, "Constipation"),
        (.diarrhea, "Diarrhea"),
        (.dizziness, "Dizziness"),
        (.moodChanges, "Mood changes"),
        (.sleepChanges, "Sleep changes"),
    ]

    private static let profileReadTypes: Set<HKObjectType> = {
        var types: Set<HKObjectType> = []
        // All 39 dietary nutrition types
        for field in NutrientField.all {
            types.insert(HKQuantityType(field.identifier))
        }
        // Characteristics
        types.insert(HKCharacteristicType(.dateOfBirth))
        types.insert(HKCharacteristicType(.biologicalSex))
        types.insert(HKCharacteristicType(.wheelchairUse))
        types.insert(HKCharacteristicType(.activityMoveMode))
        // Body measurements
        let quantities: [HKQuantityTypeIdentifier] = [
            .bodyMass, .height, .bodyFatPercentage, .leanBodyMass, .bodyMassIndex, .waistCircumference,
            // Activity & energy
            .activeEnergyBurned, .basalEnergyBurned, .stepCount,
            .distanceWalkingRunning, .distanceCycling, .distanceSwimming,
            .appleExerciseTime, .appleMoveTime, .appleStandTime, .flightsClimbed,
            .vo2Max, .physicalEffort,
            // Heart, vitals & recovery
            .restingHeartRate, .heartRateVariabilitySDNN, .heartRate,
            .walkingHeartRateAverage, .heartRateRecoveryOneMinute,
            .oxygenSaturation, .respiratoryRate,
            .bloodPressureSystolic, .bloodPressureDiastolic,
            .bodyTemperature, .appleSleepingWristTemperature,
            // Metabolic & lifestyle
            .bloodGlucose, .insulinDelivery, .numberOfAlcoholicBeverages, .bloodAlcoholContent,
            .timeInDaylight, .uvExposure,
        ]
        for id in quantities {
            types.insert(HKQuantityType(id))
        }
        // Sleep, mindfulness, workouts, rings, state of mind
        types.insert(HKCategoryType(.sleepAnalysis))
        types.insert(HKCategoryType(.mindfulSession))
        types.insert(HKObjectType.workoutType())
        types.insert(HKObjectType.activitySummaryType())
        types.insert(HKObjectType.stateOfMindType())
        // Nutrition-related symptoms
        for (id, _) in symptomIdentifiers {
            types.insert(HKCategoryType(id))
        }
        return types
    }()

    static func requestFullAccess() async throws {
        guard HKHealthStore.isHealthDataAvailable() else { throw HealthError.unavailable }
        try await store.requestAuthorization(toShare: dietaryWriteTypes, read: profileReadTypes)
    }

    static func needsFullAuthorizationPrompt() async -> Bool {
        guard HKHealthStore.isHealthDataAvailable() else { return false }
        let status = try? await store.statusForAuthorizationRequest(toShare: dietaryWriteTypes, read: profileReadTypes)
        return status == .shouldRequest
    }

    static func save(_ entry: Entry) async throws {
        guard HKHealthStore.isHealthDataAvailable() else { throw HealthError.unavailable }
        try await store.requestAuthorization(toShare: dietaryWriteTypes, read: [])
        try await remove(entry.id)

        let metadata: [String: Any] = [
            HKMetadataKeyFoodType: entry.title,
            HKMetadataKeyExternalUUID: entry.id.uuidString,
        ]
        let allowed = NutrientField.all.filter {
            store.authorizationStatus(for: HKQuantityType($0.identifier)) == .sharingAuthorized
        }
        guard !allowed.isEmpty else { throw HealthError.denied }
        let samples: [HKQuantitySample] = allowed.compactMap { field in
            let value = entry.perServing[keyPath: field.path] * entry.servings
            guard value > 0 else { return nil }
            return HKQuantitySample(
                type: HKQuantityType(field.identifier),
                quantity: HKQuantity(unit: field.unit, doubleValue: value),
                start: entry.eatenAt,
                end: entry.eatenAt,
                metadata: metadata
            )
        }
        guard !samples.isEmpty else { return }
        try await store.save(
            HKCorrelation(type: food, start: entry.eatenAt, end: entry.eatenAt, objects: Set(samples), metadata: metadata)
        )
    }

    static func remove(_ id: UUID) async throws {
        guard HKHealthStore.isHealthDataAvailable() else { return }
        let predicate = HKQuery.predicateForObjects(
            withMetadataKey: HKMetadataKeyExternalUUID,
            allowedValues: [id.uuidString]
        )
        let found = try await HKSampleQueryDescriptor(
            predicates: [.correlation(type: food, predicate: predicate)],
            sortDescriptors: []
        ).result(for: store)
        let objects: [HKObject] = found.flatMap { [$0 as HKObject] + Array($0.objects) }
        if !objects.isEmpty { try await store.delete(objects) }
    }

    static func readProfile(recentEntries: [Entry]) async -> HealthProfile {
        var profile = HealthProfile()
        guard HKHealthStore.isHealthDataAvailable() else { return profile }

        let calendar = Calendar.current
        let now = Date.now
        let startOfToday = calendar.startOfDay(for: now)
        let startOfYesterday = calendar.date(byAdding: .day, value: -1, to: startOfToday) ?? startOfToday.addingTimeInterval(-86_400)
        let sevenDaysAgo = calendar.date(byAdding: .day, value: -6, to: startOfToday) ?? startOfToday.addingTimeInterval(-6 * 86_400)
        let thirtyDaysAgo = calendar.date(byAdding: .day, value: -30, to: startOfToday) ?? startOfToday.addingTimeInterval(-30 * 86_400)

        // Characteristics
        if let dob = try? store.dateOfBirthComponents(),
           let birthDate = calendar.date(from: dob) {
            profile.age = calendar.dateComponents([.year], from: birthDate, to: now).year
        }
        if let sex = try? store.biologicalSex().biologicalSex {
            switch sex {
            case .female: profile.biologicalSex = "female"
            case .male: profile.biologicalSex = "male"
            case .other: profile.biologicalSex = "other"
            default: break
            }
        }
        if let wheelchair = try? store.wheelchairUse().wheelchairUse {
            switch wheelchair {
            case .yes: profile.wheelchairUse = "yes"
            case .no: profile.wheelchairUse = "no"
            default: break
            }
        }
        if let mode = try? store.activityMoveMode().activityMoveMode {
            switch mode {
            case .activeEnergy: profile.activityMoveMode = "active energy"
            case .appleMoveTime: profile.activityMoveMode = "move time"
            default: break
            }
        }

        // Body measurements
        let kg = HKUnit.gramUnit(with: .kilo)
        let cm = HKUnit.meterUnit(with: .centi)
        profile.weightKg = await latestQuantity(.bodyMass, unit: kg)
        if let latest = profile.weightKg,
           let older = await oldestQuantity(.bodyMass, unit: kg, since: thirtyDaysAgo) {
            profile.weightChange30dKg = latest - older
        }
        profile.heightCm = await latestQuantity(.height, unit: cm)
        if let bf = await latestQuantity(.bodyFatPercentage, unit: .percent()) {
            profile.bodyFatPercent = bf * 100
        }
        profile.leanBodyMassKg = await latestQuantity(.leanBodyMass, unit: kg)
        profile.bmi = await latestQuantity(.bodyMassIndex, unit: .count())
        if profile.bmi == nil, let w = profile.weightKg, let h = profile.heightCm, h > 0 {
            let meters = h / 100
            profile.bmi = w / (meters * meters)
        }
        profile.waistCm = await latestQuantity(.waistCircumference, unit: cm)

        // Activity & energy
        let kcal = HKUnit.kilocalorie()
        let minute = HKUnit.minute()
        let km = HKUnit.meterUnit(with: .kilo)
        profile.activeEnergyToday = await cumulativeSum(.activeEnergyBurned, unit: kcal, start: startOfToday, end: now)
        profile.activeEnergy7dAvg = await dailyAverage(.activeEnergyBurned, unit: kcal, start: sevenDaysAgo, end: startOfToday)
        profile.basalEnergyToday = await cumulativeSum(.basalEnergyBurned, unit: kcal, start: startOfToday, end: now)
        profile.basalEnergy7dAvg = await dailyAverage(.basalEnergyBurned, unit: kcal, start: sevenDaysAgo, end: startOfToday)
        profile.stepsToday = await cumulativeSum(.stepCount, unit: .count(), start: startOfToday, end: now)
        profile.steps7dAvg = await dailyAverage(.stepCount, unit: .count(), start: sevenDaysAgo, end: startOfToday)
        profile.distanceWalkRunKmToday = await cumulativeSum(.distanceWalkingRunning, unit: km, start: startOfToday, end: now)
        profile.distanceCyclingKmToday = await cumulativeSum(.distanceCycling, unit: km, start: startOfToday, end: now)
        profile.distanceSwimmingKmToday = await cumulativeSum(.distanceSwimming, unit: km, start: startOfToday, end: now)
        profile.exerciseMinutesToday = await cumulativeSum(.appleExerciseTime, unit: minute, start: startOfToday, end: now)
        profile.exerciseMinutes7dAvg = await dailyAverage(.appleExerciseTime, unit: minute, start: sevenDaysAgo, end: startOfToday)
        profile.moveMinutesToday = await cumulativeSum(.appleMoveTime, unit: minute, start: startOfToday, end: now)
        profile.standMinutesToday = await cumulativeSum(.appleStandTime, unit: minute, start: startOfToday, end: now)
        profile.flightsToday = await cumulativeSum(.flightsClimbed, unit: .count(), start: startOfToday, end: now)
        profile.activityRings = await readTodayRings(calendar: calendar, now: now)
        profile.recentWorkouts = await readWorkouts(since: sevenDaysAgo)

        // Heart, vitals & recovery
        let bpm = HKUnit.count().unitDivided(by: .minute())
        let ms = HKUnit.secondUnit(with: .milli)
        let vo2Unit = HKUnit.literUnit(with: .milli).unitDivided(by: HKUnit.gramUnit(with: .kilo).unitMultiplied(by: .minute()))
        profile.restingHeartRate = await latestQuantity(.restingHeartRate, unit: bpm)
        profile.restingHeartRate7dAvg = await discreteAverage(.restingHeartRate, unit: bpm, start: sevenDaysAgo, end: now)
        profile.hrvMs = await latestQuantity(.heartRateVariabilitySDNN, unit: ms)
        profile.hrv7dAvg = await discreteAverage(.heartRateVariabilitySDNN, unit: ms, start: sevenDaysAgo, end: now)
        profile.latestHeartRate = await latestQuantity(.heartRate, unit: bpm)
        profile.walkingHeartRateAvg = await latestQuantity(.walkingHeartRateAverage, unit: bpm)
        profile.heartRateRecovery = await latestQuantity(.heartRateRecoveryOneMinute, unit: bpm)
        profile.vo2Max = await latestQuantity(.vo2Max, unit: vo2Unit)
        if let spo2 = await latestQuantity(.oxygenSaturation, unit: .percent()) {
            profile.oxygenSaturationPercent = spo2 * 100
        }
        profile.respiratoryRate = await latestQuantity(.respiratoryRate, unit: bpm)
        profile.bloodPressureSystolic = await latestQuantity(.bloodPressureSystolic, unit: .millimeterOfMercury())
        profile.bloodPressureDiastolic = await latestQuantity(.bloodPressureDiastolic, unit: .millimeterOfMercury())
        profile.bodyTempC = await latestQuantity(.bodyTemperature, unit: .degreeCelsius())
        profile.wristTempC = await latestQuantity(.appleSleepingWristTemperature, unit: .degreeCelsius())

        // Metabolic & lifestyle
        profile.glucose = await readGlucose(startOfToday: startOfToday, sevenDaysAgo: sevenDaysAgo, now: now)
        profile.insulinToday = await cumulativeSum(.insulinDelivery, unit: .internationalUnit(), start: startOfToday, end: now)
        profile.insulin7dTotal = await cumulativeSum(.insulinDelivery, unit: .internationalUnit(), start: sevenDaysAgo, end: now)
        profile.alcoholToday = await cumulativeSum(.numberOfAlcoholicBeverages, unit: .count(), start: startOfToday, end: now)
        profile.alcohol7dTotal = await cumulativeSum(.numberOfAlcoholicBeverages, unit: .count(), start: sevenDaysAgo, end: now)
        if let bac = await latestQuantity(.bloodAlcoholContent, unit: .percent()) {
            profile.bacPercent = bac * 100
        }
        profile.daylightMinutesToday = await cumulativeSum(.timeInDaylight, unit: minute, start: startOfToday, end: now)
        profile.daylightMinutes7dAvg = await dailyAverage(.timeInDaylight, unit: minute, start: sevenDaysAgo, end: startOfToday)
        profile.uvExposureLatest = await latestQuantity(.uvExposure, unit: .count())

        // Sleep, mindfulness, mood, symptoms
        let (lastSleep, avgSleep) = await readSleep(since: sevenDaysAgo, now: now)
        profile.lastSleep = lastSleep
        profile.sleep7dAvgMinutes = avgSleep
        profile.mindfulMinutes7d = await readMindfulMinutes(since: sevenDaysAgo)
        profile.recentMoods = await readStateOfMind(since: sevenDaysAgo)
        profile.recentSymptoms = await readSymptoms(since: sevenDaysAgo)

        // All 39 dietary nutrition types
        for field in NutrientField.all {
            if let todayVal = await cumulativeSum(field.identifier, unit: field.unit, start: startOfToday, end: now), todayVal > 0 {
                profile.nutritionToday[keyPath: field.path] = todayVal
                profile.hasAnyHealthNutrition = true
            }
            if let yestVal = await cumulativeSum(field.identifier, unit: field.unit, start: startOfYesterday, end: startOfToday), yestVal > 0 {
                profile.nutritionYesterday[keyPath: field.path] = yestVal
                profile.hasAnyHealthNutrition = true
            }
            if let avgVal = await dailyAverage(field.identifier, unit: field.unit, start: sevenDaysAgo, end: startOfToday), avgVal > 0 {
                profile.nutrition7dAvg[keyPath: field.path] = avgVal
                profile.hasAnyHealthNutrition = true
            }
        }

        return profile
    }

    // MARK: - Query helpers

    private static func latestQuantity(_ id: HKQuantityTypeIdentifier, unit: HKUnit) async -> Double? {
        let type = HKQuantityType(id)
        let samples = try? await HKSampleQueryDescriptor(
            predicates: [.quantitySample(type: type)],
            sortDescriptors: [SortDescriptor(\.endDate, order: .reverse)],
            limit: 1
        ).result(for: store)
        return samples?.first?.quantity.doubleValue(for: unit)
    }

    private static func oldestQuantity(_ id: HKQuantityTypeIdentifier, unit: HKUnit, since: Date) async -> Double? {
        let type = HKQuantityType(id)
        let predicate = HKQuery.predicateForSamples(withStart: since, end: nil, options: .strictStartDate)
        let samples = try? await HKSampleQueryDescriptor(
            predicates: [.quantitySample(type: type, predicate: predicate)],
            sortDescriptors: [SortDescriptor(\.endDate, order: .forward)],
            limit: 1
        ).result(for: store)
        return samples?.first?.quantity.doubleValue(for: unit)
    }

    private static func cumulativeSum(_ id: HKQuantityTypeIdentifier, unit: HKUnit, start: Date, end: Date) async -> Double? {
        guard end > start else { return nil }
        let type = HKQuantityType(id)
        let predicate = HKQuery.predicateForSamples(withStart: start, end: end, options: .strictStartDate)
        let stats = try? await HKStatisticsQueryDescriptor(
            predicate: .quantitySample(type: type, predicate: predicate),
            options: .cumulativeSum
        ).result(for: store)
        return stats?.sumQuantity()?.doubleValue(for: unit)
    }

    private static func discreteAverage(_ id: HKQuantityTypeIdentifier, unit: HKUnit, start: Date, end: Date) async -> Double? {
        guard end > start else { return nil }
        let type = HKQuantityType(id)
        let predicate = HKQuery.predicateForSamples(withStart: start, end: end, options: .strictStartDate)
        let stats = try? await HKStatisticsQueryDescriptor(
            predicate: .quantitySample(type: type, predicate: predicate),
            options: .discreteAverage
        ).result(for: store)
        return stats?.averageQuantity()?.doubleValue(for: unit)
    }

    private static func dailyAverage(_ id: HKQuantityTypeIdentifier, unit: HKUnit, start: Date, end: Date) async -> Double? {
        guard end > start else { return nil }
        let type = HKQuantityType(id)
        let predicate = HKQuery.predicateForSamples(withStart: start, end: end, options: .strictStartDate)
        let descriptor = HKStatisticsCollectionQueryDescriptor(
            predicate: .quantitySample(type: type, predicate: predicate),
            options: .cumulativeSum,
            anchorDate: start,
            intervalComponents: DateComponents(day: 1)
        )
        guard let collection = try? await descriptor.result(for: store) else { return nil }
        var values: [Double] = []
        collection.enumerateStatistics(from: start, to: end) { stats, _ in
            if let value = stats.sumQuantity()?.doubleValue(for: unit), value > 0 {
                values.append(value)
            }
        }
        guard !values.isEmpty else { return nil }
        return values.reduce(0, +) / Double(values.count)
    }

    private static func readTodayRings(calendar: Calendar, now: Date) async -> HealthProfile.ActivityRings? {
        var comps = calendar.dateComponents([.era, .year, .month, .day], from: now)
        comps.calendar = calendar
        let predicate = HKQuery.predicateForActivitySummary(with: comps)
        let summaries = try? await HKActivitySummaryQueryDescriptor(predicate: predicate).result(for: store)
        guard let s = summaries?.first else { return nil }
        return HealthProfile.ActivityRings(
            activeEnergy: s.activeEnergyBurned.doubleValue(for: .kilocalorie()),
            activeEnergyGoal: s.activeEnergyBurnedGoal.doubleValue(for: .kilocalorie()),
            exerciseMinutes: s.appleExerciseTime.doubleValue(for: .minute()),
            exerciseGoal: s.appleExerciseTimeGoal.doubleValue(for: .minute()),
            standHours: s.appleStandHours.doubleValue(for: .count()),
            standGoal: s.appleStandHoursGoal.doubleValue(for: .count())
        )
    }

    private static func readWorkouts(since: Date) async -> [HealthProfile.WorkoutSummary] {
        let predicate = HKQuery.predicateForSamples(withStart: since, end: nil, options: .strictStartDate)
        let workouts = (try? await HKSampleQueryDescriptor(
            predicates: [.workout(predicate)],
            sortDescriptors: [SortDescriptor(\.endDate, order: .reverse)],
            limit: 12
        ).result(for: store)) ?? []
        let activeEnergyType = HKQuantityType(.activeEnergyBurned)
        return workouts.map { workout in
            let energy = workout.statistics(for: activeEnergyType)?.sumQuantity()?.doubleValue(for: .kilocalorie())
            return HealthProfile.WorkoutSummary(
                name: workoutName(workout.workoutActivityType),
                endDate: workout.endDate,
                durationMinutes: workout.duration / 60,
                calories: energy
            )
        }
    }

    private static func readGlucose(startOfToday: Date, sevenDaysAgo: Date, now: Date) async -> HealthProfile.GlucoseStats? {
        let type = HKQuantityType(.bloodGlucose)
        let unit = HKUnit.gramUnit(with: .milli).unitDivided(by: .literUnit(with: .deci))
        let predicate = HKQuery.predicateForSamples(withStart: sevenDaysAgo, end: now, options: .strictStartDate)
        let samples = (try? await HKSampleQueryDescriptor(
            predicates: [.quantitySample(type: type, predicate: predicate)],
            sortDescriptors: [SortDescriptor(\.endDate, order: .reverse)],
            limit: 200
        ).result(for: store)) ?? []
        guard let latest = samples.first else { return nil }
        let weekValues = samples.map { $0.quantity.doubleValue(for: unit) }
        let todayValues = samples.filter { $0.endDate >= startOfToday }.map { $0.quantity.doubleValue(for: unit) }
        return HealthProfile.GlucoseStats(
            latest: latest.quantity.doubleValue(for: unit),
            latestDate: latest.endDate,
            todayAverage: todayValues.isEmpty ? nil : todayValues.reduce(0, +) / Double(todayValues.count),
            todayMin: todayValues.min(),
            todayMax: todayValues.max(),
            todayCount: todayValues.count,
            weekAverage: weekValues.reduce(0, +) / Double(weekValues.count),
            weekMin: weekValues.min(),
            weekMax: weekValues.max()
        )
    }

    private static func readSleep(since: Date, now: Date) async -> (HealthProfile.SleepNight?, Double?) {
        let type = HKCategoryType(.sleepAnalysis)
        let queryStart = since.addingTimeInterval(-12 * 3600)
        let predicate = HKQuery.predicateForSamples(withStart: queryStart, end: now, options: [])
        let samples = (try? await HKSampleQueryDescriptor(
            predicates: [.categorySample(type: type, predicate: predicate)],
            sortDescriptors: [SortDescriptor(\.startDate, order: .forward)]
        ).result(for: store)) ?? []

        let asleepValues: Set<Int> = [
            HKCategoryValueSleepAnalysis.asleepUnspecified.rawValue,
            HKCategoryValueSleepAnalysis.asleepCore.rawValue,
            HKCategoryValueSleepAnalysis.asleepDeep.rawValue,
            HKCategoryValueSleepAnalysis.asleepREM.rawValue,
        ]
        let asleep = samples.filter { asleepValues.contains($0.value) }
        guard !asleep.isEmpty else { return (nil, nil) }

        // Group samples into nights separated by gaps > 3 hours
        var nights: [[HKCategorySample]] = []
        for sample in asleep {
            if let lastEnd = nights.last?.map(\.endDate).max(),
               sample.startDate.timeIntervalSince(lastEnd) <= 3 * 3600 {
                nights[nights.count - 1].append(sample)
            } else {
                nights.append([sample])
            }
        }

        func mergedMinutes(_ intervals: [(Date, Date)]) -> Double {
            let sorted = intervals.sorted { $0.0 < $1.0 }
            guard var current = sorted.first else { return 0 }
            var total: TimeInterval = 0
            for next in sorted.dropFirst() {
                if next.0 <= current.1 {
                    if next.1 > current.1 { current.1 = next.1 }
                } else {
                    total += current.1.timeIntervalSince(current.0)
                    current = next
                }
            }
            total += current.1.timeIntervalSince(current.0)
            return total / 60
        }

        func buildNight(_ group: [HKCategorySample]) -> HealthProfile.SleepNight {
            let bedtime = group.map(\.startDate).min() ?? .now
            let wakeTime = group.map(\.endDate).max() ?? .now
            let total = mergedMinutes(group.map { ($0.startDate, $0.endDate) })
            let rem = mergedMinutes(group.filter { $0.value == HKCategoryValueSleepAnalysis.asleepREM.rawValue }.map { ($0.startDate, $0.endDate) })
            let deep = mergedMinutes(group.filter { $0.value == HKCategoryValueSleepAnalysis.asleepDeep.rawValue }.map { ($0.startDate, $0.endDate) })
            let core = mergedMinutes(group.filter { $0.value == HKCategoryValueSleepAnalysis.asleepCore.rawValue }.map { ($0.startDate, $0.endDate) })
            return HealthProfile.SleepNight(bedtime: bedtime, wakeTime: wakeTime, totalMinutes: total, remMinutes: rem, deepMinutes: deep, coreMinutes: core)
        }

        let built = nights.map(buildNight).filter { $0.totalMinutes >= 60 }
        let last = built.last
        let avg = built.isEmpty ? nil : built.map(\.totalMinutes).reduce(0, +) / Double(built.count)
        return (last, avg)
    }

    private static func readMindfulMinutes(since: Date) async -> Double? {
        let type = HKCategoryType(.mindfulSession)
        let predicate = HKQuery.predicateForSamples(withStart: since, end: nil, options: .strictStartDate)
        let samples = (try? await HKSampleQueryDescriptor(
            predicates: [.categorySample(type: type, predicate: predicate)],
            sortDescriptors: []
        ).result(for: store)) ?? []
        guard !samples.isEmpty else { return nil }
        return samples.reduce(0.0) { $0 + $1.endDate.timeIntervalSince($1.startDate) / 60 }
    }

    private static func readStateOfMind(since: Date) async -> [HealthProfile.MoodEntry] {
        let predicate = HKQuery.predicateForSamples(withStart: since, end: nil, options: .strictStartDate)
        let samples = (try? await HKSampleQueryDescriptor(
            predicates: [.stateOfMind(predicate)],
            sortDescriptors: [SortDescriptor(\.endDate, order: .reverse)],
            limit: 10
        ).result(for: store)) ?? []
        return samples.map { sample in
            HealthProfile.MoodEntry(
                date: sample.endDate,
                kind: sample.kind == .dailyMood ? "daily mood" : "momentary",
                valence: sample.valence,
                labels: sample.labels.map(moodLabelName),
                associations: sample.associations.map(moodAssociationName)
            )
        }
    }

    private static func moodLabelName(_ label: HKStateOfMind.Label) -> String {
        switch label {
        case .amazed: "amazed"
        case .amused: "amused"
        case .angry: "angry"
        case .anxious: "anxious"
        case .ashamed: "ashamed"
        case .brave: "brave"
        case .calm: "calm"
        case .content: "content"
        case .disappointed: "disappointed"
        case .discouraged: "discouraged"
        case .disgusted: "disgusted"
        case .embarrassed: "embarrassed"
        case .excited: "excited"
        case .frustrated: "frustrated"
        case .grateful: "grateful"
        case .guilty: "guilty"
        case .happy: "happy"
        case .hopeless: "hopeless"
        case .irritated: "irritated"
        case .jealous: "jealous"
        case .joyful: "joyful"
        case .lonely: "lonely"
        case .passionate: "passionate"
        case .peaceful: "peaceful"
        case .proud: "proud"
        case .relieved: "relieved"
        case .sad: "sad"
        case .scared: "scared"
        case .stressed: "stressed"
        case .surprised: "surprised"
        case .worried: "worried"
        case .annoyed: "annoyed"
        case .confident: "confident"
        case .drained: "drained"
        case .hopeful: "hopeful"
        case .indifferent: "indifferent"
        case .overwhelmed: "overwhelmed"
        case .satisfied: "satisfied"
        @unknown default: "other"
        }
    }

    private static func moodAssociationName(_ association: HKStateOfMind.Association) -> String {
        switch association {
        case .community: "community"
        case .currentEvents: "current events"
        case .dating: "dating"
        case .education: "education"
        case .family: "family"
        case .fitness: "fitness"
        case .friends: "friends"
        case .health: "health"
        case .hobbies: "hobbies"
        case .identity: "identity"
        case .money: "money"
        case .partner: "partner"
        case .selfCare: "self care"
        case .spirituality: "spirituality"
        case .tasks: "tasks"
        case .travel: "travel"
        case .work: "work"
        case .weather: "weather"
        @unknown default: "other"
        }
    }

    private static func readSymptoms(since: Date) async -> [HealthProfile.SymptomEntry] {
        var found: [HealthProfile.SymptomEntry] = []
        let predicate = HKQuery.predicateForSamples(withStart: since, end: nil, options: .strictStartDate)
        for (id, name) in symptomIdentifiers {
            let type = HKCategoryType(id)
            let samples = (try? await HKSampleQueryDescriptor(
                predicates: [.categorySample(type: type, predicate: predicate)],
                sortDescriptors: [SortDescriptor(\.endDate, order: .reverse)],
                limit: 5
            ).result(for: store)) ?? []
            for sample in samples {
                let severity: String
                if id == .appetiteChanges {
                    switch HKCategoryValueAppetiteChanges(rawValue: sample.value) {
                    case .decreased: severity = "decreased"
                    case .increased: severity = "increased"
                    case .noChange: severity = "no change"
                    default: severity = "logged"
                    }
                } else {
                    switch HKCategoryValueSeverity(rawValue: sample.value) {
                    case .mild: severity = "mild"
                    case .moderate: severity = "moderate"
                    case .severe: severity = "severe"
                    case .notPresent: continue
                    default: severity = "present"
                    }
                }
                found.append(HealthProfile.SymptomEntry(name: name, severity: severity, date: sample.endDate))
            }
        }
        return found.sorted { $0.date > $1.date }
    }

    private static func workoutName(_ type: HKWorkoutActivityType) -> String {
        switch type {
        case .running: "Running"
        case .walking: "Walking"
        case .cycling: "Cycling"
        case .hiking: "Hiking"
        case .traditionalStrengthTraining: "Strength training"
        case .functionalStrengthTraining: "Functional strength"
        case .highIntensityIntervalTraining: "HIIT"
        case .swimming: "Swimming"
        case .yoga: "Yoga"
        case .pilates: "Pilates"
        case .rowing: "Rowing"
        case .elliptical: "Elliptical"
        case .stairClimbing: "Stair climbing"
        case .coreTraining: "Core training"
        case .cooldown: "Cooldown"
        case .dance, .cardioDance: "Dance"
        case .basketball: "Basketball"
        case .soccer: "Soccer"
        case .tennis: "Tennis"
        case .pickleball: "Pickleball"
        case .mindAndBody: "Mind & body"
        default: "Workout"
        }
    }
}
