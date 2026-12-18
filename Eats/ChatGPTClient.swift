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
            "instructions": Self.instructions,
            "input": [["type": "message", "role": "user", "content": [["type": "input_text", "text": prompt]]]],
            "tools": [["type": "web_search"]],
            "stream": true,
            "store": false,
            "reasoning": ["effort": "low"],
            "text": ["format": ["type": "json_schema", "name": "food_log", "strict": true, "schema": Self.schema]],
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

    private static let instructions = """
    You turn a short note about what someone ate into food log entries with accurate nutrition. Search the web \
    for branded, chain restaurant and packaged foods, preferring the maker's official nutrition information. For \
    generic foods use USDA-style values. One entry per distinct food or drink. perServing is for one of the \
    serving you describe (for example "1 slice, large hand tossed") and servings is how many were eaten. If size \
    or amount isn't given, assume a typical single meal and say what you assumed in one short sentence. Sodium \
    and cholesterol are milligrams, the other nutrients grams, energy in kcal. Work out date and time from the \
    note relative to Now: "yesterday", "last night", "monday" and so on. With no time mentioned use a sensible \
    time for the meal named, or the current time if it's today and no meal is named. If the note refers to \
    something logged before ("same as yesterday"), reuse it from the recent list. Never invent a source: leave \
    sourceTitle and sourceURL empty if you didn't find one. If the note isn't about food or drink, return no \
    items and explain briefly in problem.
    Reply with only a JSON object shaped like {"items":[{"name","brand","serving","servings",\
    "perServing":{"calories","protein","carbs","fat","saturatedFat","fiber","sugar","sodium","cholesterol"},\
    "date":"YYYY-MM-DD","time":"HH:mm","assumption","sourceTitle","sourceURL"}],"problem":""}
    """

    private static let schema: [String: Any] = {
        func object(_ properties: [String: Any]) -> [String: Any] {
            ["type": "object", "additionalProperties": false, "required": Array(properties.keys), "properties": properties]
        }
        let text: [String: Any] = ["type": "string"]
        let number: [String: Any] = ["type": "number"]
        let nutrients = ["calories", "protein", "carbs", "fat", "saturatedFat", "fiber", "sugar", "sodium", "cholesterol"]
        let item = object([
            "name": text, "brand": text, "serving": text, "servings": number,
            "perServing": object(Dictionary(uniqueKeysWithValues: nutrients.map { ($0, number) })),
            "date": text, "time": text, "assumption": text, "sourceTitle": text, "sourceURL": text,
        ])
        return object(["items": ["type": "array", "items": item], "problem": text])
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
