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

enum Health {
    private static let store = HKHealthStore()
    private static let food = HKCorrelationType(.food)

    private static let fields: [(HKQuantityTypeIdentifier, HKUnit, KeyPath<Nutrients, Double>)] = [
        (.dietaryEnergyConsumed, .kilocalorie(), \.calories),
        (.dietaryProtein, .gram(), \.protein),
        (.dietaryCarbohydrates, .gram(), \.carbs),
        (.dietaryFatTotal, .gram(), \.fat),
        (.dietaryFatSaturated, .gram(), \.saturatedFat),
        (.dietaryFiber, .gram(), \.fiber),
        (.dietarySugar, .gram(), \.sugar),
        (.dietarySodium, .gramUnit(with: .milli), \.sodium),
        (.dietaryCholesterol, .gramUnit(with: .milli), \.cholesterol),
    ]

    static func save(_ entry: Entry) async throws {
        guard HKHealthStore.isHealthDataAvailable() else { throw HealthError.unavailable }
        let types = Set(fields.map { HKQuantityType($0.0) })
        try await store.requestAuthorization(toShare: types, read: [])
        try await remove(entry.id)

        let metadata: [String: Any] = [
            HKMetadataKeyFoodType: entry.title,
            HKMetadataKeyExternalUUID: entry.id.uuidString,
        ]
        let allowed = fields.filter { store.authorizationStatus(for: HKQuantityType($0.0)) == .sharingAuthorized }
        guard !allowed.isEmpty else { throw HealthError.denied }
        let samples: [HKQuantitySample] = allowed.compactMap { identifier, unit, path in
            let value = entry.perServing[keyPath: path] * entry.servings
            guard value > 0 else { return nil }
            return HKQuantitySample(type: HKQuantityType(identifier), quantity: HKQuantity(unit: unit, doubleValue: value),
                                    start: entry.eatenAt, end: entry.eatenAt, metadata: metadata)
        }
        guard !samples.isEmpty else { return }
        try await store.save(HKCorrelation(type: food, start: entry.eatenAt, end: entry.eatenAt,
                                           objects: Set(samples), metadata: metadata))
    }

    static func remove(_ id: UUID) async throws {
        guard HKHealthStore.isHealthDataAvailable() else { return }
        let predicate = HKQuery.predicateForObjects(withMetadataKey: HKMetadataKeyExternalUUID,
                                                    allowedValues: [id.uuidString])
        let found = try await HKSampleQueryDescriptor(
            predicates: [.correlation(type: food, predicate: predicate)], sortDescriptors: []
        ).result(for: store)
        let objects: [HKObject] = found.flatMap { [$0 as HKObject] + Array($0.objects) }
        if !objects.isEmpty { try await store.delete(objects) }
    }
}
