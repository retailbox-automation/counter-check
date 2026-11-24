import CCCore
import Foundation

/// Shared fixtures live at the repository root (shared/fixtures) so the Swift and TypeScript suites read the same cases.
enum Fixtures {
    static let repo: URL = URL(fileURLWithPath: #filePath)
        .deletingLastPathComponent()  // CCCoreTests
        .deletingLastPathComponent()  // Tests
        .deletingLastPathComponent()  // CounterCheckCore
        .deletingLastPathComponent()  // ios
        .deletingLastPathComponent()  // repo root
    static let root = repo.appendingPathComponent("shared/fixtures")

    static func data(_ name: String) throws -> Data { try Data(contentsOf: root.appendingPathComponent(name)) }

    static func json(_ name: String) throws -> [String: Any] {
        try JSONSerialization.jsonObject(with: data(name)) as! [String: Any]
    }

    static func jsonl(_ name: String) throws -> [[String: Any]] {
        let text = try String(contentsOf: root.appendingPathComponent(name), encoding: .utf8)
        return try text.split(separator: "\n").map { try JSONSerialization.jsonObject(with: Data($0.utf8)) as! [String: Any] }
    }

    nonisolated(unsafe) static var cards: [String: ScheduleCard] = [:]
    static let lock = NSLock()

    static func card(_ key: String) throws -> ScheduleCard {
        lock.lock(); defer { lock.unlock() }
        if let c = cards[key] { return c }
        let c = try ScheduleCard.decode(data("cards/\(key).json"))
        cards[key] = c
        return c
    }

    static func templateDefaults() throws -> [String: String] {
        let t = try JSONSerialization.jsonObject(with: Data(contentsOf: repo.appendingPathComponent("remoteconfig.template.json"))) as! [String: Any]
        let p = t["parameters"] as! [String: [String: Any]]
        return p.mapValues { ($0["defaultValue"] as! [String: String])["value"]! }
    }
}

/// Scripted cloud model: returns queued JSON answers and records every prompt.
final class ScriptedModel: JSONModel, @unchecked Sendable {
    let name: String
    private var answers: [Result<Any, Error>]
    private(set) var prompts: [String] = []
    private let lock = NSLock()

    init(_ name: String, _ answers: [Result<Any, Error>]) {
        self.name = name
        self.answers = answers
    }

    func generateJSON(prompt: String) async throws -> (json: Data, inCloud: Bool) {
        let next: Result<Any, Error>? = lock.withLock {
            prompts.append(prompt)
            return answers.isEmpty ? nil : answers.removeFirst()
        }
        guard let next else { throw NSError(domain: "ScriptedModel", code: 1) }
        return (try JSONSerialization.data(withJSONObject: try next.get()), true)
    }
}

struct ScriptedError: Error {}
