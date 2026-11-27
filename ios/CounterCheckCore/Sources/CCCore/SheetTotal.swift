import Foundation

extension Rows {
    /// A label that ends with the word "total" ("Menu Total:", "TOTAL", "Grand total") — not a service line that
    /// merely contains the word.
    static let totalLabel = RX(#"\btotal\s*[:.]?\s*$"#, caseInsensitive: true)

    public struct PrintedTotal: Sendable, Equatable {
        /// The amount as read ("$1,486.78"); nil when the amount next to the label is not readable exactly
        /// ("$ 801.0û"): the line still marks where the services end, but there is nothing to check the sums against.
        public var token: String?
        /// Vision y (bottom-left origin) of the "total" label.
        public var y: Double
    }

    /// The total printed on the sheet ("Menu Total: $1,486.78"): an amount on the right, on the same printed line as a
    /// label ending with "total". The grouping into lines skips that line on purpose, so the total is read separately.
    /// With several labels (menu total … total) the lowest one that has an amount next to it wins, even if OCR damaged
    /// that amount (then `token` is nil and the check is "absent"); nil when there is no such label at all.
    public static func printedTotalLine(_ observations: [Observation]) -> PrintedTotal? {
        let items = observations.filter { $0.conf >= 0.3 }
        let labels = items.filter { $0.x < 0.75 && totalLabel.test($0.text.trimmingCharacters(in: .whitespacesAndNewlines)) }
            .sorted { $0.y < $1.y }
        for label in labels {
            var best: (token: String, exact: Bool, dy: Double)?
            for p in items where p.x > max(0.55, label.x) {
                let t = p.text.trimmingCharacters(in: .whitespacesAndNewlines)
                let flag = Price.parse(t).flag
                guard flag != .missing && flag != .unreadable && flag != .free else { continue }
                let dy = abs(p.y - label.y)
                // same printed line: a phone photo may be skewed, so allow for the horizontal distance
                guard dy < 0.012 + 0.03 * abs(p.x - label.x) else { continue }
                if best == nil || dy < best!.dy { best = (t, flag == .ok || flag == .repaired, dy) }
            }
            if let best { return PrintedTotal(token: best.exact ? best.token : nil, y: label.y) }
        }
        return nil
    }

    public static func printedTotal(_ observations: [Observation]) -> String? { printedTotalLine(observations)?.token ?? nil }

    /// Rows printed below the total line (footers such as "Prices do not include tax") are not service lines.
    /// Without a readable total nothing is dropped.
    public static func dropBelowTotal(_ rows: [Row], total: PrintedTotal?) -> [Row] {
        guard let total else { return rows }
        return rows.filter { $0.y > total.y - 0.02 }
    }

    /// A price may have slid onto the next line: exactly one line has no price at all and it is the first or the last
    /// line, so the other prices may each sit one line off. The sum stays the same, so the totals check cannot see it.
    /// On the 128 sheets of the core measurement this flags the one sheet that really had shifted prices, and two
    /// sheets that had not — so it only warns; it never moves a price.
    public static func priceShiftSuspected(_ lines: [SheetLine]) -> Bool {
        guard lines.count >= 4 else { return false }
        let unpriced = lines.indices.filter { lines[$0].priceFlag == .missing }
        return unpriced.count == 1 && (unpriced[0] == 0 || unpriced[0] == lines.count - 1)
    }

    /// Vision observations in the order the measured grouping expects (left to right, as the measurement helper
    /// sorted them before grouping).
    public static func measurementOrder(_ observations: [Observation]) -> [Observation] {
        observations.enumerated().sorted { a, b in
            a.element.x != b.element.x ? a.element.x < b.element.x : a.offset < b.offset
        }.map(\.element)
    }
}
