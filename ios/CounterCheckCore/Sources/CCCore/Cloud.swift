import Foundation

/// The cloud step: one Gemini call per sheet (Firebase AI Logic) for the lines the phone could not decide. The prompt
/// is the one the core measurement sent (card v2 + rules v2 + numbered lines), byte for byte the same as web/core.
public enum Cloud {
    public static let rulesV2 = """
    You check lines of a car dealer's service sheet against the factory maintenance schedule card above.
    Label each line:
    - ON_SCHEDULE: every part of the line is one of the DUE NOW services. Words about grade, quantity or wording do not change that: "full synthetic", "0W-20", "up to 5 qt", "svc", "service", "R&R", "chg", "replace", "perform", op codes. Any inspection, check, top-off of fluids, measuring, or road test is part of "Routine inspections" when that is DUE NOW.
    - ADD_ON: the line includes anything that is not a DUE NOW service: a product, additive, conditioner, chemical, treatment, cleaning, flush, sanitizer, protection, plan, nitrogen, balancing, or a service listed as NOT DUE AT THIS MILEAGE; also a DUE NOW service bundled with such an extra ("w/", "+", "incl.", "pkg", "bundle"). Dealer words like "recommended", "factory recommended" or "due now" do not make a line scheduled.
    - REPAIR_OR_FEE: a repair or a part replaced because of wear or a fault (brake pads, rotors, tires, alignment, battery, wiper blades, belts, sensors, struts, gaskets), a diagnosis or software update, or a fee or charge.
    - UNCLEAR: you cannot tell what the line is.
    matched_item: the DUE NOW service name the line contains, or "" if none.
    """

    static let inspectionOnly = " — INSPECTION ONLY: servicing, flushing, changing or replacing any inspected part or fluid is NOT due"

    static func thousands(_ n: Int) -> String {
        var s = String(n)
        var i = s.count - 3
        while i > 0 {
            s.insert(",", at: s.index(s.startIndex, offsetBy: i))
            i -= 3
        }
        return s
    }

    /// The card as the model reads it (same text on the device and in the cloud).
    public static func cardText(_ c: ScheduleCard) -> String {
        var out = ["FACTORY SCHEDULE CARD: \(c.year) \(c.make) \(c.model), \(thousands(c.mileage))-mile service.", "DUE NOW:"]
        for it in c.items {
            let al = it.aliases.isEmpty ? "" : " (also called: \(it.aliases.prefix(8).joined(separator: ", ")))"
            let insp = it.name.range(of: "inspect", options: .caseInsensitive) != nil ? inspectionOnly : ""
            let page = it.page.map { " [page \($0)]" } ?? ""
            out.append("- \(it.name)\(al)\(insp)\(page)")
        }
        if !c.notThisInterval.isEmpty {
            out.append("NOT DUE AT THIS MILEAGE:")
            for it in c.notThisInterval {
                let al = it.aliases.isEmpty ? "" : " (also called: \(it.aliases.prefix(5).joined(separator: ", ")))"
                let nd = (it.nextDueMileage ?? 0) != 0 ? " — next due at \(thousands(it.nextDueMileage!)) miles" : ""
                out.append("- \(it.name)\(al)\(nd)")
            }
        }
        return out.joined(separator: "\n")
    }

    public struct Request: Sendable, Equatable {
        public var prompt: String
        /// Line ids in prompt order (n = index + 1).
        public var sent: [String]
        /// Header lines and lines without a price, removed before sending.
        public var dropped: [String]
        /// UTF-8 size of what leaves the phone: the whole prompt, and the line texts alone.
        public var bytesTotal: Int
        public var bytesLines: Int
    }

    public static func buildRequest(card: ScheduleCard, lines: [Line]) throws -> Request {
        var sent: [Line] = []
        var dropped: [String] = []
        for l in lines {
            if l.priced == false || Privacy.isHeaderLine(l.text) { dropped.append(l.id) } else { sent.append(Line(id: l.id, text: Privacy.redact(l.text))) }
        }
        let numbered = sent.enumerated().map { "\($0.offset + 1). \($0.element.text)" }.joined(separator: "\n")
        let prompt = "\(cardText(card))\n\n\(rulesV2)\n\nLINES:\n\(numbered)\n\nReturn one entry per line number."
        try Privacy.assertNothingPersonal(prompt)
        return Request(prompt: prompt, sent: sent.map(\.id), dropped: dropped, bytesTotal: prompt.utf8.count, bytesLines: numbered.utf8.count)
    }

    public struct LineAnswer: Equatable, Sendable {
        public var label: CloudLabel
        public var matchedItem: String

        public init(label: CloudLabel, matchedItem: String) {
            self.label = label
            self.matchedItem = matchedItem
        }
    }

    /// Answers by line id from the model's JSON. Unknown numbers, bad labels and repeated numbers are ignored.
    public static func parseAnswer(_ data: Data, sent: [String]) -> [String: LineAnswer] {
        guard let arr = (try? JSONSerialization.jsonObject(with: data)) as? [Any] else { return [:] }
        var out: [String: LineAnswer] = [:]
        for e in arr {
            guard let d = e as? [String: Any], let num = d["n"] as? NSNumber, CFGetTypeID(num) != CFBooleanGetTypeID(),
                  num.doubleValue == num.doubleValue.rounded(), num.doubleValue >= 1,
                  let ls = d["label"] as? String, let label = CloudLabel(rawValue: ls),
                  let m = d["matched_item"] as? String, m.utf16.count <= 400 else { continue }
            let n = num.intValue
            guard n <= sent.count else { continue }
            let id = sent[n - 1]
            if out[id] != nil { continue }
            out[id] = LineAnswer(label: label, matchedItem: m)
        }
        return out
    }
}

/// A model that answers JSON for the cloud step (Firebase AI Logic in the app, a scripted model in tests).
public protocol JSONModel: Sendable {
    var name: String { get }
    /// Returns the JSON text and whether it came from the cloud.
    func generateJSON(prompt: String) async throws -> (json: Data, inCloud: Bool)
}

public protocol CloudLabeler: Sendable {
    var model: String { get }
    func label(_ request: Cloud.Request) async throws -> [String: Cloud.LineAnswer]
}

public struct JSONCloudLabeler: CloudLabeler {
    public enum Failure: Error { case notFromCloud }
    let jsonModel: any JSONModel
    public var model: String { jsonModel.name }

    public init(_ model: any JSONModel) { jsonModel = model }

    public func label(_ request: Cloud.Request) async throws -> [String: Cloud.LineAnswer] {
        let r = try await jsonModel.generateJSON(prompt: request.prompt)
        guard r.inCloud else { throw Failure.notFromCloud }
        return Cloud.parseAnswer(r.json, sent: request.sent)
    }
}
