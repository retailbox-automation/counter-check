import Foundation

/// Sheet totals by code, in integer cents, and the check against the printed total (same rules as
/// web/core/src/totals.ts). A price repair is applied only when exactly one way makes the lines add up.
public enum Totals {
    public struct PricedLine: Sendable {
        public var lineId: String
        public var label: Label
        public var priceCents: Int?
        public var priceFlag: PriceFlag
        public var priceMinCents: Int?
        public var priceMaxCents: Int?

        public init(_ l: SheetLine, label: Label) {
            lineId = l.lineId
            self.label = label
            priceCents = l.priceCents
            priceFlag = l.priceFlag
            priceMinCents = l.priceMinCents
            priceMaxCents = l.priceMaxCents
        }
    }

    public enum Check: String, Sendable {
        case match, repaired, filled, mismatch, incomplete, absent
    }

    public struct Fix: Equatable, Sendable {
        public enum Reason: String, Sendable { case decimalShift = "decimal_shift", filledFromTotal = "filled_from_total" }
        public var lineId: String
        public var fromCents: Int?
        public var toCents: Int
        public var reason: Reason

        public init(lineId: String, fromCents: Int?, toCents: Int, reason: Reason) {
            self.lineId = lineId
            self.fromCents = fromCents
            self.toCents = toCents
            self.reason = reason
        }
    }

    public struct Result: Sendable {
        public var menuCents: Int
        public var byLabelCents: [Label: Int]
        public var byLabelLines: [Label: Int]
        public var check: Check
        /// printed - lines, when the check is mismatch.
        public var diffCents: Int?
        public var printedCents: Int?
        public var fixes: [Fix]
        public var unpriced: [String]
    }

    /// Above this many prices without a point, no decimal-shift repair is tried (too many ways to add up).
    public static let maxShiftable = 10

    /// The printed total, if the token is a readable amount.
    public static func printedCents(_ token: String?) -> Int? {
        guard let token else { return nil }
        let p = Price.parse(token)
        return p.flag == .ok || p.flag == .repaired ? p.cents : nil
    }

    public static func compute(_ lines: [PricedLine], printed: Int?) -> Result {
        let unknownLines = lines.filter { $0.priceCents == nil }
        let shiftable = lines.filter { $0.priceFlag == .noDecimal && $0.priceCents != nil && $0.priceCents! % 100 == 0 }
        let known = lines.reduce(0) { $0 + ($1.priceCents ?? 0) }
        var fixes: [Fix] = []
        var check: Check
        var diff: Int?

        if let printed {
            if known == printed && unknownLines.isEmpty {
                check = .match
            } else {
                var options: [[Fix]] = []
                // Every non-empty subset of the prices printed without a point (at most maxShiftable of them).
                var shiftSets: [[PricedLine]] = []
                if shiftable.count <= maxShiftable {
                    for mask in 1..<(1 << shiftable.count) {
                        shiftSets.append(shiftable.indices.filter { mask & (1 << $0) != 0 }.map { shiftable[$0] })
                    }
                }
                func shifted(_ set: [PricedLine]) -> Int { set.reduce(known) { $0 - $1.priceCents! + $1.priceCents! / 100 } }
                func shiftFixes(_ set: [PricedLine]) -> [Fix] {
                    set.map { Fix(lineId: $0.lineId, fromCents: $0.priceCents, toCents: $0.priceCents! / 100, reason: .decimalShift) }
                }
                func fill(_ sum: Int) -> Fix? {
                    guard unknownLines.count == 1, let u = unknownLines.first else { return nil }
                    let rest = printed - sum
                    let lo = u.priceMinCents ?? 0
                    let hi = u.priceMaxCents ?? Int.max
                    return rest >= lo && rest <= hi ? Fix(lineId: u.lineId, fromCents: nil, toCents: rest, reason: .filledFromTotal) : nil
                }
                for set in shiftSets {
                    let s = shifted(set)
                    if unknownLines.isEmpty && s == printed { options.append(shiftFixes(set)) }
                    if let f = fill(s) { options.append(shiftFixes(set) + [f]) }
                }
                if let f0 = fill(known) { options.append([f0]) }
                if options.count == 1 {
                    fixes = options[0]
                    check = fixes.contains { $0.reason == .filledFromTotal } ? .filled : .repaired
                } else if !unknownLines.isEmpty {
                    check = .incomplete
                } else {
                    check = .mismatch
                    diff = printed - known
                }
            }
        } else {
            check = unknownLines.isEmpty ? .absent : .incomplete
        }

        let fixed = Dictionary(uniqueKeysWithValues: fixes.map { ($0.lineId, $0.toCents) })
        var by = Dictionary(uniqueKeysWithValues: Label.allCases.map { ($0, 0) })
        var count = by
        var menu = 0
        var unpriced: [String] = []
        for l in lines {
            count[l.label, default: 0] += 1
            guard let c = fixed[l.lineId] ?? l.priceCents else {
                unpriced.append(l.lineId)
                continue
            }
            by[l.label, default: 0] += c
            menu += c
        }
        return Result(menuCents: menu, byLabelCents: by, byLabelLines: count, check: check, diffCents: diff, printedCents: printed, fixes: fixes, unpriced: unpriced)
    }
}
