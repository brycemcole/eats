import Foundation

struct CodexModel: Identifiable, Hashable {
    let slug: String
    let name: String
    var id: String { slug }
}

enum ChatGPTClientError: LocalizedError {
    case http(Int, String)
    case emptyResponse
    case unreadable

    var errorDescription: String? {
        switch self {
        case .http(429, _): "ChatGPT usage limit reached. Try again later."
        case .http(0, let message): message
        case .http(let code, let message): message.isEmpty ? "ChatGPT returned an error (HTTP \(code))." : message
        case .emptyResponse: "ChatGPT didn't return anything."
        case .unreadable: "ChatGPT's answer couldn't be read. Try again."
        }
    }
}

struct ChatGPTClient {
    static let defaultModel = "gpt-5.5"
    static let clientVersion = "0.163.0"
    private static let base = URL(string: "https://chatgpt.com/backend-api/codex")!

    let account: ChatGPTAccount

    func models() async throws -> [CodexModel] {
        var components = URLComponents(url: Self.base.appending(path: "models"), resolvingAgainstBaseURL: false)!
        components.queryItems = [.init(name: "client_version", value: Self.clientVersion)]
        let (data, _) = try await send { creds in
            var request = URLRequest(url: components.url!)
            authorize(&request, creds)
            return request
        }
        guard let json = try JSONSerialization.jsonObject(with: data) as? [String: Any],
              let list = json["models"] as? [[String: Any]] else { return [] }
        let usable = list.filter { item in
            guard item["slug"] is String else { return false }
            if item["visibility"] as? String == "hide" { return false }
            if item["supported_in_api"] as? Bool == false { return false }
            return true
        }
        return usable
            .sorted { ($0["priority"] as? Int ?? .max) < ($1["priority"] as? Int ?? .max) }
            .map { item in
                let slug = item["slug"] as! String
                return CodexModel(slug: slug, name: (item["display_name"] as? String) ?? slug)
            }
    }

    func lookUp(_ text: String, recent: [Entry]) async throws -> [Entry] {
        let model = await ModelResolver.resolve(
            account: account,
            current: UserDefaults.standard.string(forKey: "chatgptModel") ?? Self.defaultModel
        )
        UserDefaults.standard.set(model, forKey: "chatgptModel")

        let stamp = DateFormatter()
        stamp.locale = Locale(identifier: "en_US_POSIX")
        stamp.dateFormat = "yyyy-MM-dd HH:mm"
        let now = DateFormatter()
        now.locale = stamp.locale
        now.dateFormat = "EEEE yyyy-MM-dd HH:mm"

        var prompt = "Now: \(now.string(from: .now)) (\(TimeZone.current.identifier)). Region: \(Locale.current.region?.identifier ?? "US")."
        if !recent.isEmpty {
            prompt += "\nRecently logged, newest first:\n" + recent.map {
                "- \(stamp.string(from: $0.eatenAt)) | \($0.title) | \($0.serving) x \($0.servings.formatted()) | \(Int($0.calories)) kcal"
            }.joined(separator: "\n")
        }
        prompt += "\n\nThe person wrote: \(text)"

        var body: [String: Any] = [
            "model": model,
            "instructions": Self.foodInstructions,
            "input": [["type": "message", "role": "user", "content": [["type": "input_text", "text": prompt]]]],
            "tools": [["type": "web_search"]],
            "stream": true,
            "store": false,
            "reasoning": ["effort": "low"],
            "text": ["format": ["type": "json_schema", "name": "food_log", "strict": true, "schema": Self.foodSchema]],
        ]
        let output: String
        do {
            output = try await stream(body)
        } catch ChatGPTClientError.http(400, _) {
            body["reasoning"] = nil
            body["text"] = nil
            output = try await stream(body)
        }
        guard let start = output.firstIndex(of: "{"), let end = output.lastIndex(of: "}"), start < end,
              let answer = try? JSONDecoder().decode(Answer.self, from: Data(output[start...end].utf8))
        else { throw ChatGPTClientError.unreadable }
        guard !answer.items.isEmpty else {
            throw ChatGPTClientError.http(0, answer.problem.isEmpty ? "That didn't look like food. Try naming what you ate." : answer.problem)
        }
        return answer.items.map { item in
            Entry(
                name: item.name, brand: item.brand, serving: item.serving, servings: max(item.servings, 0.25),
                perServing: item.perServing,
                eatenAt: min(stamp.date(from: "\(item.date) \(item.time)") ?? .now, .now),
                note: item.assumption, sourceTitle: item.sourceTitle, sourceURL: item.sourceURL
            )
        }
    }

    struct BackfillAnswer: Decodable {
        let perServing: Nutrients
        let sourceTitle: String
        let sourceURL: String
    }

    func backfillNutrients(for entry: Entry) async throws -> BackfillAnswer {
        let model = await ModelResolver.resolve(
            account: account,
            current: UserDefaults.standard.string(forKey: "chatgptModel") ?? Self.defaultModel
        )
        UserDefaults.standard.set(model, forKey: "chatgptModel")

        let coreSummary = NutrientField.core.map { field in
            "\(field.key): \(field.format(entry.perServing[keyPath: field.path]))"
        }.joined(separator: ", ")

        var prompt = """
        Food: \(entry.title)
        Brand: \(entry.brand.isEmpty ? "none / generic" : entry.brand)
        Serving: \(entry.serving)
        Existing perServing core values: \(coreSummary)
        """
        if !entry.note.isEmpty {
            prompt += "\nOriginal note: \(entry.note)"
        }
        if !entry.sourceTitle.isEmpty || !entry.sourceURL.isEmpty {
            prompt += "\nExisting source: \(entry.sourceTitle) \(entry.sourceURL)"
        }

        var body: [String: Any] = [
            "model": model,
            "instructions": Self.backfillInstructions,
            "input": [["type": "message", "role": "user", "content": [["type": "input_text", "text": prompt]]]],
            "tools": [["type": "web_search"]],
            "stream": true,
            "store": false,
            "reasoning": ["effort": "low"],
            "text": ["format": ["type": "json_schema", "name": "nutrient_backfill", "strict": true, "schema": Self.backfillSchema]],
        ]
        let output: String
        do {
            output = try await stream(body)
        } catch ChatGPTClientError.http(400, _) {
            body["reasoning"] = nil
            body["text"] = nil
            output = try await stream(body)
        }
        guard let start = output.firstIndex(of: "{"), let end = output.lastIndex(of: "}"), start < end,
              let answer = try? JSONDecoder().decode(BackfillAnswer.self, from: Data(output[start...end].utf8))
        else { throw ChatGPTClientError.unreadable }
        return answer
    }

    struct ReminderDraft: Decodable {
        struct Item: Decodable {
            let fireDate: String
            let title: String
            let body: String
            let reason: String
            let category: String
        }
        let summary: String
        let notifications: [Item]
    }

    func planReminders(
        profile: HealthProfile,
        recentEntries: [Entry],
        preferences: ReminderPreferences,
        recentHistory: [ReminderRecord],
        now: Date = .now
    ) async throws -> ReminderDraft {
        let model = await ModelResolver.resolve(
            account: account,
            current: UserDefaults.standard.string(forKey: "chatgptModel") ?? Self.defaultModel
        )
        UserDefaults.standard.set(model, forKey: "chatgptModel")

        let stamp = DateFormatter()
        stamp.locale = Locale(identifier: "en_US_POSIX")
        stamp.dateFormat = "yyyy-MM-dd HH:mm"
        let fullNow = DateFormatter()
        fullNow.locale = stamp.locale
        fullNow.dateFormat = "EEEE yyyy-MM-dd HH:mm"

        let earliest = now.addingTimeInterval(TimeInterval(ReminderRules.minimumLeadMinutes * 60))
        let latest = now.addingTimeInterval(TimeInterval(ReminderRules.horizonHours * 3600))

        var sections: [String] = [
            "Now: \(fullNow.string(from: now)) (\(TimeZone.current.identifier)). Region: \(Locale.current.region?.identifier ?? "US").",
            "Scheduling window: earliest \(stamp.string(from: earliest)) (at least \(ReminderRules.minimumLeadMinutes) min from now), latest \(stamp.string(from: latest)).",
            "Quiet hours (never schedule inside): \(preferences.quietHoursDescription) local time.",
            "Spacing: at least \(ReminderRules.minimumSpacingMinutes) minutes between notifications. Max \(ReminderRules.maxPerDay) per calendar day, \(ReminderRules.maxTotal) total.",
        ]

        let note = preferences.goalsNote.trimmingCharacters(in: .whitespacesAndNewlines)
        if !note.isEmpty {
            sections.append("Person's goals & schedule note: \(note)")
        }

        if !recentHistory.isEmpty {
            let lines = recentHistory.suffix(12).map { item in
                "  - \(stamp.string(from: item.fireDate)): \(item.title) (\(item.category))"
            }
            sections.append("Recently delivered or previously planned reminders (avoid repeating the same angle):\n" + lines.joined(separator: "\n"))
        }

        sections.append("Health & nutrition snapshot:\n" + profile.promptDescription(recentEntries: recentEntries, now: now))

        var body: [String: Any] = [
            "model": model,
            "instructions": Self.reminderInstructions,
            "input": [["type": "message", "role": "user", "content": [["type": "input_text", "text": sections.joined(separator: "\n\n")]]]],
            "stream": true,
            "store": false,
            "reasoning": ["effort": "low"],
            "text": ["format": ["type": "json_schema", "name": "reminder_plan", "strict": true, "schema": Self.reminderSchema]],
        ]
        let output: String
        do {
            output = try await stream(body)
        } catch ChatGPTClientError.http(400, _) {
            body["reasoning"] = nil
            body["text"] = nil
            output = try await stream(body)
        }
        guard let start = output.firstIndex(of: "{"), let end = output.lastIndex(of: "}"), start < end,
              let draft = try? JSONDecoder().decode(ReminderDraft.self, from: Data(output[start...end].utf8))
        else { throw ChatGPTClientError.unreadable }
        return draft
    }

    private struct Answer: Decodable {
        struct Item: Decodable {
            let name: String
            let brand: String
            let serving: String
            let servings: Double
            let perServing: Nutrients
            let date: String
            let time: String
            let assumption: String
            let sourceTitle: String
            let sourceURL: String
        }
        let items: [Item]
        let problem: String
    }

    private func stream(_ body: [String: Any]) async throws -> String {
        let payload = try JSONSerialization.data(withJSONObject: body)
        let (bytes, response) = try await sendStreaming { creds in
            var r = URLRequest(url: Self.base.appending(path: "responses"))
            r.httpMethod = "POST"
            r.timeoutInterval = 120
            authorize(&r, creds)
            r.setValue("application/json", forHTTPHeaderField: "Content-Type")
            r.setValue("text/event-stream", forHTTPHeaderField: "Accept")
            r.httpBody = payload
            return r
        }
        let status = (response as? HTTPURLResponse)?.statusCode ?? 0
        if status != 200 {
            var data = Data()
            for try await byte in bytes { data.append(byte); if data.count > 8000 { break } }
            throw ChatGPTClientError.http(status, Self.errorMessage(data))
        }
        var output = ""
        var completedText: String?
        for try await line in bytes.lines {
            guard line.hasPrefix("data:") else { continue }
            let raw = line.dropFirst(5).trimmingCharacters(in: .whitespaces)
            guard raw != "[DONE]", let json = try? JSONSerialization.jsonObject(with: Data(raw.utf8)) as? [String: Any],
                  let type = json["type"] as? String else { continue }
            switch type {
            case "response.output_text.delta":
                output += json["delta"] as? String ?? ""
            case "response.output_text.done":
                completedText = json["text"] as? String
            case "response.failed", "error":
                let error = (json["response"] as? [String: Any])?["error"] as? [String: Any] ?? json["error"] as? [String: Any]
                throw ChatGPTClientError.http(500, error?["message"] as? String ?? "ChatGPT couldn't finish the request.")
            default: break
            }
        }
        let result = completedText ?? output
        guard !result.isEmpty else { throw ChatGPTClientError.emptyResponse }
        return result
    }

    private func authorize(_ request: inout URLRequest, _ creds: ChatGPTCredentials) {
        request.setValue("Bearer \(creds.accessToken)", forHTTPHeaderField: "Authorization")
        request.setValue(creds.accountId, forHTTPHeaderField: "ChatGPT-Account-Id")
        request.setValue("codex_cli_rs", forHTTPHeaderField: "originator")
    }

    private func send(_ make: (ChatGPTCredentials) -> URLRequest) async throws -> (Data, URLResponse) {
        var result = try await URLSession.shared.data(for: make(try await account.validCredentials()))
        if (result.1 as? HTTPURLResponse)?.statusCode == 401 {
            result = try await URLSession.shared.data(for: make(try await account.refresh()))
        }
        let status = (result.1 as? HTTPURLResponse)?.statusCode ?? 0
        guard status == 200 else { throw ChatGPTClientError.http(status, Self.errorMessage(result.0)) }
        return result
    }

    private func sendStreaming(_ make: (ChatGPTCredentials) -> URLRequest) async throws -> (URLSession.AsyncBytes, URLResponse) {
        var result = try await URLSession.shared.bytes(for: make(try await account.validCredentials()))
        if (result.1 as? HTTPURLResponse)?.statusCode == 401 {
            result.0.task.cancel()
            result = try await URLSession.shared.bytes(for: make(try await account.refresh()))
        }
        return result
    }

    private static func errorMessage(_ data: Data) -> String {
        guard let json = try? JSONSerialization.jsonObject(with: data) as? [String: Any] else { return "" }
        if let detail = json["detail"] as? String { return detail }
        if let error = json["error"] as? [String: Any], let message = error["message"] as? String { return message }
        return ""
    }

    private static let foodInstructions: String = {
        let unitList = NutrientField.all.map { "\($0.key) (\($0.unitLabel))" }.joined(separator: ", ")
        return """
        You turn a short note about what someone ate into food log entries with accurate, complete nutrition. Search the web \
        for branded, chain restaurant and packaged foods, preferring the maker's official nutrition information. For \
        generic foods and whole foods (like fruits, vegetables, eggs, meat, grains), use USDA FoodData Central values and \
        fill in the vitamins, minerals, electrolytes, unsaturated fats, water, and caffeine accurately — do not lazily \
        leave micronutrients at 0 when the food meaningfully contains them (for example, a medium orange contains roughly \
        70 mg vitamin C, 40 mcg folate, 237 mg potassium, 52 mg calcium, plus thiamin, vitamin A, magnesium, and copper). \
        Only use 0 when a nutrient is absent or genuinely negligible or completely unknown for a branded item without data. \
        One entry per distinct food or drink. perServing is for one of the serving you describe (for example \
        "1 slice, large hand tossed") and servings is how many were eaten. If size or amount isn't given, assume a \
        typical single meal and say what you assumed in one short sentence. Exact units for perServing: \(unitList). \
        Work out date and time from the note relative to Now: "yesterday", "last night", "monday" and so on. With no time \
        mentioned use a sensible time for the meal named, or the current time if it's today and no meal is named. If the \
        note refers to something logged before ("same as yesterday"), reuse it from the recent list. Never invent a source: \
        leave sourceTitle and sourceURL empty if you didn't find one. If the note isn't about food or drink, return no \
        items and explain briefly in problem.
        Reply with only a JSON object matching the food_log schema.
        """
    }()

    private static let foodSchema: [String: Any] = {
        func object(_ properties: [String: Any]) -> [String: Any] {
            ["type": "object", "additionalProperties": false, "required": Array(properties.keys), "properties": properties]
        }
        let text: [String: Any] = ["type": "string"]
        let number: [String: Any] = ["type": "number"]
        let nutrientProps = Dictionary(uniqueKeysWithValues: NutrientField.all.map { field in
            (field.key, ["type": "number", "description": "\(field.label) in \(field.unitLabel)"] as [String: Any])
        })
        let item = object([
            "name": text, "brand": text, "serving": text, "servings": number,
            "perServing": object(nutrientProps),
            "date": text, "time": text, "assumption": text, "sourceTitle": text, "sourceURL": text,
        ])
        return object(["items": ["type": "array", "items": item], "problem": text])
    }()

    private static let backfillInstructions: String = {
        let unitList = NutrientField.all.map { "\($0.key) (\($0.unitLabel))" }.joined(separator: ", ")
        return """
        You complete the nutrition profile for an existing food log entry so all vitamins, minerals, electrolytes, \
        unsaturated fats, water, and caffeine can be backfilled into Apple Health for its original date. \
        Keep the exact serving described and keep the existing core calories and macros consistent unless a value is \
        obviously impossible. Use official brand/restaurant data when available and USDA FoodData Central values for \
        generic foods and whole foods (for example, a medium orange has roughly 70 mg vitamin C, 40 mcg folate, \
        237 mg potassium, 52 mg calcium, plus thiamin, vitamin A, magnesium, and copper). Use 0 only when a nutrient \
        is absent, negligible, or truly unavailable. Never invent a source: leave sourceTitle and sourceURL empty if \
        you didn't verify one. Exact units for perServing: \(unitList).
        Reply with only a JSON object matching the nutrient_backfill schema.
        """
    }()

    private static let backfillSchema: [String: Any] = {
        func object(_ properties: [String: Any]) -> [String: Any] {
            ["type": "object", "additionalProperties": false, "required": Array(properties.keys), "properties": properties]
        }
        let text: [String: Any] = ["type": "string"]
        let nutrientProps = Dictionary(uniqueKeysWithValues: NutrientField.all.map { field in
            (field.key, ["type": "number", "description": "\(field.label) in \(field.unitLabel)"] as [String: Any])
        })
        return object([
            "perServing": object(nutrientProps),
            "sourceTitle": text,
            "sourceURL": text,
        ])
    }()

    private static let reminderInstructions = """
    You are Eats' calm, practical nutrition reminder planner. Using the person's full Apple Health profile and recent meals, \
    schedule a small set of genuinely useful, well-timed local notifications across the rest of today and tomorrow morning/afternoon \
    (within the provided scheduling window).

    What to look for across the whole health profile:
    - Meal timing & calorie balance: compare calories eaten today against BMR/basal + active energy burn and workouts; notice \
    long gaps since the last meal around realistic meal windows (lunch, afternoon snack, dinner, tomorrow breakfast).
    - Sugar & blood glucose: if sugar today is high, rising fast, or paired with elevated blood glucose, plan a helpful check-in \
    later (not immediately) suggesting protein, fiber, or walking/hydration balance.
    - Sodium, potassium & blood pressure: flag high sodium intake or high BP paired with low potassium or low water.
    - Protein & workout recovery: after workouts or on active days, check protein and carbs toward recovery.
    - Fiber, vitamins & minerals: look at both today and 7-day averages (e.g. vitamin C, vitamin D especially when daylight is low, \
    iron, magnesium, calcium, folate, B12, potassium, zinc) and suggest specific realistic foods, not supplements by default.
    - Hydration, caffeine & sleep: notice low water relative to exercise/heat/headache/fatigue symptoms; gently protect evening \
    sleep when sleep duration is short or caffeine is logged late.
    - Mood & symptoms: factor in fatigue, headache, bloating, heartburn, nausea, dizziness, appetite changes, or low mood gently \
    without diagnosing anything.

    Timing rules (strict):
    - NEVER schedule right after Now or within the minimum lead time. Never schedule inside quiet hours.
    - Space notifications at least the minimum spacing apart. Pick natural clock moments (e.g. 16:30, 19:00, 09:00).
    - Return 2 to 5 high-value notifications total (fewer is better than filler). If it's already late or the day looks balanced, \
    focus notifications on tomorrow's best moments.
    - Do not repeat the same reminder angle from recent history unless the data meaningfully changed.

    Style:
    - Calm, direct, concrete, human. Never preachy, shaming, alarmist, or robotic.
    - Reference actual numbers, times, workouts, or foods from the snapshot when useful.
    - Title: crisp, <= 45 chars, plain text (no sparkles or emoji spam).
    - Body: 1-2 short actionable sentences.
    - Reason: 1 short sentence explaining why this notification and time were chosen.
    - Category: one of meal_timing, sugar, sodium, hydration, caffeine, protein, fiber, micronutrients, workout_recovery, sleep_energy, balance.
    - Never claim to diagnose or treat a medical condition.
    - Summary: 1 concise sentence summarizing today's overall nutrition and health context.

    Reply with only a JSON object matching the reminder_plan schema.
    """

    private static let reminderSchema: [String: Any] = {
        func object(_ properties: [String: Any]) -> [String: Any] {
            ["type": "object", "additionalProperties": false, "required": Array(properties.keys), "properties": properties]
        }
        let text: [String: Any] = ["type": "string"]
        let category: [String: Any] = [
            "type": "string",
            "enum": [
                "meal_timing", "sugar", "sodium", "hydration", "caffeine",
                "protein", "fiber", "micronutrients", "workout_recovery", "sleep_energy", "balance",
            ],
        ]
        let notification = object([
            "fireDate": ["type": "string", "description": "Local time formatted YYYY-MM-DD HH:mm"],
            "title": text,
            "body": text,
            "reason": text,
            "category": category,
        ])
        return object([
            "summary": text,
            "notifications": ["type": "array", "items": notification],
        ])
    }()
}

enum ModelResolver {
    static let validatedKey = "chatgptModelValidated.v2"
    static let userChosenKey = "chatgptModelUserChosen"

    static func resolve(account: ChatGPTAccount, current: String) async -> String {
        let defaults = UserDefaults.standard
        if defaults.string(forKey: validatedKey) == current { return current }
        guard let models = try? await ChatGPTClient(account: account).models(), !models.isEmpty else { return current }
        let keepCurrent = defaults.bool(forKey: userChosenKey) && models.contains { $0.slug == current }
        let chosen = keepCurrent ? current : models[0].slug
        defaults.set(chosen, forKey: validatedKey)
        return chosen
    }
}
