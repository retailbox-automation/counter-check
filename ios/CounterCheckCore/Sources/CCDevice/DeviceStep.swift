import CCCore
import Foundation
import FoundationModels

/// The answer Apple Foundation Models gives for one sheet line (the measured on-device step, approach B2).
@Generable
public struct LineLabelAnswer: Sendable {
    @Guide(description: "the label", .anyOf(["ON_SCHEDULE", "ADD_ON", "UNKNOWN", "REPAIR_OR_FEE", "UNCLEAR"]))
    public var label: String
    @Guide(description: "the DUE NOW service name the line contains, or empty")
    public var matched_item: String

    public init(label: String, matched_item: String) {
        self.label = label
        self.matched_item = matched_item
    }

    /// An answer with a label outside the list counts as UNCLEAR (goes to the cloud).
    public var deviceAnswer: DeviceAnswer {
        DeviceAnswer(label: ModelLabel(rawValue: label) ?? .unclear, matchedItem: matched_item)
    }
}

public enum DeviceStep {
    /// Session instructions: the card, then the rules — the same text as in the measurement.
    public static func instructions(_ card: ScheduleCard) -> String {
        Cloud.cardText(card) + "\n\n" + Cloud.rulesV2
    }

    public static func prompt(_ line: Line) -> String { "Line: " + line.text }
}

/// A DeviceLabeler over any way to ask the on-device model: Firebase AI Logic `.systemModel()` in the app
/// (CCFirebase), FoundationModels directly in command-line checks, a script in tests.
public struct SessionDeviceLabeler: DeviceLabeler {
    public typealias Ask = @Sendable (_ instructions: String, _ prompt: String) async throws -> LineLabelAnswer
    public let name: String
    let ask: Ask

    public init(name: String, ask: @escaping Ask) {
        self.name = name
        self.ask = ask
    }

    public func label(_ line: Line, card: ScheduleCard) async throws -> DeviceAnswer {
        try await ask(DeviceStep.instructions(card), DeviceStep.prompt(line)).deviceAnswer
    }
}

/// Apple Foundation Models without Firebase (greedy, as measured). For command-line checks on a Mac; the app uses
/// the Firebase AI Logic path in CCFirebase.
public enum SystemModelAsk {
    public static var available: Bool {
        if case .available = SystemLanguageModel.default.availability { return true }
        return false
    }

    public static let ask: SessionDeviceLabeler.Ask = { instructions, prompt in
        let session = LanguageModelSession(instructions: instructions)
        let r = try await session.respond(to: prompt, generating: LineLabelAnswer.self, options: GenerationOptions(samplingMode: .greedy))
        return r.content
    }
}
