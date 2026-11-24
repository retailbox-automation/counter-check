import Foundation

/// Remote Config values with defaults in code; keys and defaults equal remoteconfig.template.json and web/core.
public struct CCConfig: Equatable, Sendable {
    public enum Key {
        public static let cloudModel = "cloud_model"
        public static let cardModel = "card_model"
        public static let cloudEnabled = "cloud_enabled"
        public static let webDeviceEnabled = "web_device_enabled"
        public static let cloudMaxLines = "cloud_max_lines"
        public static let all = [cloudModel, cardModel, cloudEnabled, webDeviceEnabled, cloudMaxLines]
    }

    /// Cloud model for the lines the phone could not decide (one call per sheet).
    public var cloudModel = "gemini-3.5-flash-lite"
    /// Cloud model that builds a schedule card from a factory guide, once per vehicle model.
    public var cardModel = "gemini-4-hydrogen"
    /// Master switch for every cloud call.
    public var cloudEnabled = true
    /// On-device labeling in Chrome (not used on iOS); off until measured.
    public var webDeviceEnabled = false
    /// Most lines in one cloud call.
    public var cloudMaxLines = 40

    public static let `default` = CCConfig()

    public init() {}

    static let modelName = RX(#"^[a-z0-9][a-z0-9.\-]{0,63}$"#)

    /// Unreadable values keep defaults and are reported; an unreadable switch fails closed.
    public init(remoteValues v: [String: String], problems: inout [String]) {
        if let s = v[Key.cloudModel] { if Self.modelName.test(s) { cloudModel = s } else { problems.append(Key.cloudModel) } }
        if let s = v[Key.cardModel] { if Self.modelName.test(s) { cardModel = s } else { problems.append(Key.cardModel) } }
        if let s = v[Key.cloudEnabled] {
            if s == "true" || s == "false" { cloudEnabled = s == "true" } else { cloudEnabled = false; problems.append(Key.cloudEnabled) }
        }
        if let s = v[Key.webDeviceEnabled] {
            if s == "true" || s == "false" { webDeviceEnabled = s == "true" } else { webDeviceEnabled = false; problems.append(Key.webDeviceEnabled) }
        }
        if let s = v[Key.cloudMaxLines] {
            let t = s.trimmingCharacters(in: .whitespacesAndNewlines)
            if (1...3).contains(t.count), t.allSatisfy({ ("0"..."9").contains($0) }), let n = Int(t), (1...200).contains(n) {
                cloudMaxLines = n
            } else {
                problems.append(Key.cloudMaxLines)
            }
        }
    }

    /// Defaults as Remote Config strings (for RemoteConfig.setDefaults).
    public var remoteDefaults: [String: String] {
        [Key.cloudModel: cloudModel, Key.cardModel: cardModel, Key.cloudEnabled: String(cloudEnabled),
         Key.webDeviceEnabled: String(webDeviceEnabled), Key.cloudMaxLines: String(cloudMaxLines)]
    }
}

/// Texts the screens show; equal to web/core/src/uiText.ts and shared/fixtures/ui-text.json.
public enum UIText {
    public static func label(_ l: Label) -> String {
        switch l {
        case .onSchedule: "On the factory schedule"
        case .addOn: "Not on the factory schedule at this mileage"
        case .repairOrFee: "Repair or fee: ask the service advisor"
        case .unknown: "Not checked"
        }
    }

    /// Shown with every add-on: the schedule is a minimum, not a list of everything a car may need.
    public static let notNeededNote = "Not on the factory schedule does not mean not needed. Ask the service advisor why it is recommended."
    public static let cardUnverified = "This schedule card was built by the cloud and has not been checked by a person. Check the page numbers in the guide."
    public static let priceCheck = "Check this price on the sheet."
    public static let totalMismatch = "The lines do not add up to the printed total. Check the prices on the sheet."
}

/// What a screen needs from one sheet: totals per group and what left the phone.
public struct SheetSummary: Sendable {
    public var totals: Totals.Result
    public var bytesSent: Int
    public var linesSent: Int

    public init(lines: [SheetLine], verdicts: [LineVerdict], printedTotal: String?, cloud: Route.CloudStep? = nil) {
        let byId = Dictionary(verdicts.map { ($0.lineId, $0) }, uniquingKeysWith: { a, _ in a })
        let priced = lines.compactMap { l in byId[l.lineId].map { Totals.PricedLine(l, label: $0.label) } }
        totals = Totals.compute(priced, printed: Totals.printedCents(printedTotal))
        let sent = cloud?.called == true ? cloud?.request : nil
        bytesSent = sent?.bytesTotal ?? 0
        linesSent = sent?.sent.count ?? 0
    }
}
