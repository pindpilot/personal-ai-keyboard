import Foundation

/// Minimal Roman Punjabi spelling fixer. Sends only the text the user chose to fix.
struct Corrector: Sendable {
    let accountID: String
    let token: String
    let freePlanConfirmed: Bool

    static let system = """
    You are a spelling fixer for Roman Punjabi (Punjabi written in English letters, often mixed with Hindi and English words) used in casual chats between close people.
    Fix ONLY clear spelling mistakes, typos, missing or doubled letters, and inconsistent spellings of the same word. Use the common, clean Roman Punjabi spelling.
    Hard rules:
    - Do NOT translate. Do NOT change the meaning. Do NOT add, remove or reorder words.
    - Keep his casual tone, slang, grammar, emojis, punctuation, capital letters and line breaks as they are.
    - Do not make it formal, fancy or "AI sounding". It must still read like a normal person typing.
    - If the text is already fine, return it unchanged.
    - Reply with the corrected text only. No quotes, no notes, no explanation.
    """

    static let examples: [(String, String)] = [
        ("main tenu bhut miss kr reha han", "main tenu bahut miss kar reha haan"),
        ("tu kithe ae yaar kdo da fon ni chuk rhi", "tu kithe ae yaar kado da phone ni chuk rahi"),
        ("aj main uni nhi aunda mere sir che dard aw", "aj main uni nhi aunda mere sir ch dard aa"),
        ("Good morning jaan, din vadiya jave", "Good morning jaan, din vadiya jave")
    ]

    static func clean(_ raw: String, original: String) -> String? {
        var text = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        if text.count >= 2, text.hasPrefix("\""), text.hasSuffix("\"") { text = String(text.dropFirst().dropLast()) }
        text = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !text.isEmpty else { return nil }
        let a = original.split(whereSeparator: { $0.isWhitespace }).count
        let b = text.split(whereSeparator: { $0.isWhitespace }).count
        guard a > 0, abs(a - b) * 4 <= max(a, 4) else { return nil }
        return text
    }

    func fix(_ original: String) async throws -> String {
        guard freePlanConfirmed else { throw KeyboardFailure.freePlanNotConfirmed }
        guard accountID.count == 32, accountID.allSatisfy({ $0.isHexDigit }), !token.isEmpty else { throw KeyboardFailure.missingConfiguration }
        var messages: [[String: String]] = [["role": "system", "content": Corrector.system]]
        for (bad, good) in Corrector.examples { messages.append(["role": "user", "content": bad]); messages.append(["role": "assistant", "content": good]) }
        messages.append(["role": "user", "content": original])
        do { return try await run(model: "@cf/meta/llama-3.3-70b-instruct-fp8-fast", messages: messages, original: original) }
        catch KeyboardFailure.quota { throw KeyboardFailure.quota }
        catch KeyboardFailure.malformed { throw KeyboardFailure.malformed }
        catch { return try await run(model: "@cf/meta/llama-3.1-8b-instruct", messages: messages, original: original) }
    }

    private func run(model: String, messages: [[String: String]], original: String) async throws -> String {
        var request = URLRequest(url: URL(string: "https://api.cloudflare.com/client/v4/accounts/\(accountID)/ai/run/\(model)")!)
        request.httpMethod = "POST"; request.timeoutInterval = 30
        request.setValue("Bearer " + token, forHTTPHeaderField: "Authorization")
        request.setValue("application/json", forHTTPHeaderField: "Content-Type")
        request.httpBody = try JSONSerialization.data(withJSONObject: ["messages": messages, "max_tokens": 600, "temperature": 0.1])
        let (data, response) = try await URLSession.shared.data(for: request)
        guard let http = response as? HTTPURLResponse else { throw KeyboardFailure.network }
        switch http.statusCode {
        case 200...299: break
        case 429, 402: throw KeyboardFailure.quota
        case 401: throw KeyboardFailure.missingConfiguration
        default: throw KeyboardFailure.network
        }
        let root = try JSONSerialization.jsonObject(with: data) as? [String: Any]
        guard root?["success"] as? Bool == true, let result = root?["result"] as? [String: Any],
              let raw = result["response"] as? String, let text = Corrector.clean(raw, original: original) else { throw KeyboardFailure.malformed }
        return text
    }
}
