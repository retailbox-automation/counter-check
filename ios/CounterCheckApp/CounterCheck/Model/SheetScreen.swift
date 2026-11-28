import CCCore
import Foundation

/// Everything screen B shows for one checked sheet, computed by code from the sheet lines and the verdicts:
/// groups with line counts and sums in integer cents, the price tower, notes and the questions for the service advisor.
struct SheetScreen {
    struct Row: Equatable, Identifiable {
        var id: String
        var text: String
        var priceText: String
        /// Cents used for sums and the tower (nil: no readable price).
        var cents: Int?
        var priceNeedsCheck: Bool
        var label: Label
        var source: Source
        var matchedItem: String?
        /// The DUE NOW card item the line contains (matched item checked against the card), if any.
        var dueItem: String?
        /// A card item listed as not due at this mileage that the line names, if any.
        var notDue: NotDueItem?
        var page: Int?
        var note: String?
        /// A charge printed under the services (shop charges, tax, fees), grouped as a fee by code.
        var isCharge = false
    }

    struct Group: Equatable, Identifiable {
        var label: Label
        var rows: [Row]
        var cents: Int
        var id: String { label.rawValue }
        /// Service lines of the group (the header's line count adds these up) and printed charges kept apart.
        var serviceCount: Int { rows.filter { !$0.isCharge }.count }
        var chargeCount: Int { rows.filter(\.isCharge).count }

        /// "5 lines" without charges; "5 lines + 1 charge" with them (short: "5 + 1 fee"), so the group counts add up
        /// to the header's line count and the printed charge is named apart.
        func countText(short: Bool = false) -> String {
            let n = serviceCount, m = chargeCount
            let lines = "\(n) line\(n == 1 ? "" : "s")"
            guard m > 0 else { return lines }
            let charges = short ? "\(m) fee\(m == 1 ? "" : "s")" : "\(m) charge\(m == 1 ? "" : "s")"
            if n == 0 { return charges }
            return short ? "\(n) + \(charges)" : "\(lines) + \(charges)"
        }
    }

    struct Block: Equatable, Identifiable {
        var id: String
        var label: Label
        /// Share of the priced total, 0…1 (heights are computed from prices, never drawn by hand).
        var share: Double
    }

    var groups: [Group]
    var blocks: [Block]
    var lineCount: Int
    var totalCents: Int
    var totals: Totals.Result
    var unknownCount: Int
    /// One price may have slid onto the next line (see Rows.priceShiftSuspected): warn, and do not fill the line
    /// without a price from the printed total (under a shift that would give it a neighbour's price).
    var shiftSuspected: Bool
    /// Most service lines have no price on the sheet (only a total is printed): no tower, no sums, ask for prices.
    var unpricedSheet: Bool
    /// The printed total as read (shown when lines have no prices).
    var printedTotalCents: Int?

    static let order: [Label] = [.onSchedule, .addOn, .repairOrFee, .unknown]

    init(lines: [SheetLine], verdicts: [LineVerdict], card: ScheduleCard, printedTotal: String?, chargeIds: Set<String> = []) {
        let byId = Dictionary(verdicts.map { ($0.lineId, $0) }, uniquingKeysWith: { a, _ in a })
        // header lines (name, VIN, RO …) have no verdict: they are not service lines and are not shown
        let shown = lines.filter { byId[$0.lineId] != nil }
        let summary = SheetSummary(lines: shown, verdicts: verdicts, printedTotal: printedTotal)
        totals = summary.totals
        let service = shown.filter { !chargeIds.contains($0.lineId) }
        let unpriced = Rows.unpricedSheet(service)
        unpricedSheet = unpriced
        printedTotalCents = Totals.printedCents(printedTotal)
        let shift = !unpriced && Rows.priceShiftSuspected(service)
        shiftSuspected = shift
        let fixes = Dictionary(summary.totals.fixes.filter { !(shift && $0.reason == .filledFromTotal) }.map { ($0.lineId, $0) },
                               uniquingKeysWith: { a, _ in a })
        var rows: [Row] = []
        for l in shown {
            let v = byId[l.lineId]!
            var cents = l.priceCents
            var needsCheck = false
            switch l.priceFlag {
            case .ok, .free: break
            case .repaired: needsCheck = true
            case .partial, .noDecimal, .missing, .unreadable: needsCheck = true
            }
            if let f = fixes[l.lineId] { cents = f.toCents; needsCheck = true }
            let due = Self.dueItem(card, v.matchedItem)
            let notDue = due == nil ? Self.notDueItem(card, v.matchedItem) : nil
            rows.append(Row(id: l.lineId, text: l.text, priceText: Self.priceText(l, cents: cents), cents: cents,
                            priceNeedsCheck: needsCheck, label: v.label, source: v.source, matchedItem: v.matchedItem,
                            dueItem: due?.name, notDue: notDue, page: v.page ?? due?.page,
                            note: chargeIds.contains(l.lineId) ? "Printed on the sheet under the services" : Self.note(v, card: card),
                            isCharge: chargeIds.contains(l.lineId)))
        }
        groups = Self.order.compactMap { label in
            let r = rows.filter { $0.label == label }
            return r.isEmpty ? nil : Group(label: label, rows: r, cents: r.reduce(0) { $0 + ($1.cents ?? 0) })
        }
        let pricedTotal = rows.reduce(0) { $0 + max(0, $1.cents ?? 0) }
        blocks = groups.flatMap { g in
            g.rows.compactMap { r in
                guard let c = r.cents, c > 0, pricedTotal > 0 else { return nil }
                return Block(id: r.id, label: r.label, share: Double(c) / Double(pricedTotal))
            }
        }
        lineCount = rows.filter { !$0.isCharge }.count   // service lines; printed charges are shown apart
        totalCents = pricedTotal
        unknownCount = rows.filter { $0.label == .unknown }.count
    }

    static func norm(_ s: String) -> String { s.trimmingCharacters(in: .whitespacesAndNewlines).lowercased() }

    /// A model's matched item counts only if it is a DUE NOW item of the card (its name or one of its aliases).
    static func dueItem(_ card: ScheduleCard, _ matched: String?) -> CardItem? {
        guard let matched, !norm(matched).isEmpty else { return nil }
        let m = norm(matched)
        return card.items.first { norm($0.name) == m || $0.aliases.contains { norm($0) == m } }
    }

    static func notDueItem(_ card: ScheduleCard, _ matched: String?) -> NotDueItem? {
        guard let matched, !norm(matched).isEmpty else { return nil }
        let m = norm(matched)
        return card.notThisInterval.first { norm($0.name) == m || $0.aliases.contains { norm($0) == m } }
    }

    static func priceText(_ l: SheetLine, cents: Int?) -> String {
        switch l.priceFlag {
        case .free: return cents.map { $0 == 0 ? "Included" : Price.format($0) } ?? "Included"
        case .partial:
            if let lo = l.priceMinCents, let hi = l.priceMaxCents { return "\(Price.format(lo))–\(Price.format(hi))" }
            return "Price unclear"
        case .missing: return "No price"
        case .unreadable: return "Price unclear"
        default: return cents.map(Price.format) ?? "Price unclear"
        }
    }

    /// Short note under a line: what part is on the schedule (page), or why it is not decided.
    static func note(_ v: LineVerdict, card: ScheduleCard) -> String? {
        let due = dueItem(card, v.matchedItem)
        let pageText = (v.page ?? due?.page).map { " · schedule p. \($0)" } ?? ""
        switch v.label {
        case .onSchedule:
            return "\(due?.name ?? v.matchedItem ?? "Scheduled service")\(pageText)"
        case .addOn:
            if let due { return "\(due.name) inside is on the schedule\(pageText)" }
            if let nd = notDueItem(card, v.matchedItem) {
                let p = nd.page.map { " · p. \($0)" } ?? ""
                if let next = nd.nextDueMileage, next > 0 { return "Schedule: \(nd.name) is due at \(miles(next)) miles\(p)" }
                return "Schedule: \(nd.name) is not due at this mileage\(p)"
            }
            return nil
        case .repairOrFee:
            return "Only the technician knows if it is needed"
        case .unknown:
            return v.source == .cloud ? "The cloud could not tell either" : nil
        }
    }

    /// Who decided, in the words of the screen.
    static func sourceText(_ s: Source) -> String {
        switch s {
        case .code: "strict code on this iPhone"
        case .device: "Apple's on-device model"
        case .cloud: "Gemini in the cloud"
        case .none: "not checked yet"
        }
    }

    /// Questions to ask the service advisor, built by code from the labels (no model writes them).
    func advisorQuestions(mileage: Int) -> [String] {
        let miles = Self.miles(mileage)
        var out: [String] = []
        if unpricedSheet {
            out.append("The sheet has no price for each line. Can you price each line before I decide?")
        }
        for g in groups {
            for r in g.rows where !r.isCharge {
                switch r.label {
                case .onSchedule:
                    continue
                case .addOn:
                    if let due = r.dueItem {
                        out.append("“\(r.text)”: can you do only “\(due)” (it is on the factory schedule) without the extra?")
                    } else if let nd = r.notDue, let next = nd.nextDueMileage, next > 0 {
                        out.append("“\(r.text)”: the factory schedule lists “\(nd.name)” at \(Self.miles(next)) miles, not \(miles). Why do you recommend it now?")
                    } else {
                        out.append("“\(r.text)” is not on the factory schedule at \(miles) miles. Why do you recommend it for my car?")
                    }
                case .repairOrFee:
                    out.append("“\(r.text)”: what did you find on my car? Can you show me the measurement or the part?")
                case .unknown:
                    out.append("“\(r.text)”: what exactly is this, and is it on the factory schedule?")
                }
            }
        }
        if totals.check == .mismatch {
            out.append("The lines do not add up to the printed total. Can you go over the prices with me?")
        }
        return out
    }

    static func miles(_ n: Int) -> String {
        let f = NumberFormatter()
        f.numberStyle = .decimal
        f.locale = Locale(identifier: "en_US")
        return f.string(from: NSNumber(value: n)) ?? String(n)
    }
}

/// Group names on screen B (short, as in the approved screen) and the pill on each line.
enum GroupText {
    static func title(_ l: Label) -> String {
        switch l {
        case .onSchedule: "On the factory schedule"
        case .addOn: "Dealer add-ons"
        case .repairOrFee: "Repair or fee"
        case .unknown: "Unknown"
        }
    }

    static func pill(_ l: Label) -> String {
        switch l {
        case .onSchedule: "On the factory schedule"
        case .addOn: "Dealer add-on"
        case .repairOrFee: "Ask the advisor"
        case .unknown: "Unknown"
        }
    }
}

/// The line label of the core (SwiftUI has its own `Label` view).
typealias LineLabel = CCCore.Label
