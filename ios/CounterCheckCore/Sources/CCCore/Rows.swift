import Foundation

/// Groups Apple Vision text observations of a sheet photo into sheet lines (port of the measured grouping).
/// Names sit on the left, prices on the right; a phone photo is skewed, so the skew is estimated and prices are
/// aligned to names in reading order (dynamic programming), which keeps a price from sliding onto the next line.
public enum Rows {
    /// One Vision observation: normalized coordinates, origin bottom-left (Vision's convention).
    public struct Observation: Codable, Sendable, Equatable {
        public var text: String
        public var x: Double
        public var y: Double
        public var conf: Double

        public init(text: String, x: Double, y: Double, conf: Double) {
            self.text = text
            self.x = x
            self.y = y
            self.conf = conf
        }
    }

    public struct Row: Sendable, Equatable {
        public var text: String
        /// The raw price token as read (nil if the line has none).
        public var priceToken: String?
        public var y: Double
        /// The printed line starts with a round bullet ("• REPLACE …").
        public var bulleted: Bool = false
    }

    /// Which right-hand observations count as prices.
    public enum PriceTokens: Sendable {
        /// Exactly the measured rule: "$12.34", "1,234.56", "N/C", "INCL", "NO CHARGE".
        case strict
        /// Also tokens OCR damaged ("123.5ął", ".272.00", "$19.9S", "1995"): they become prices with a flag, so
        /// the noise does not end up in the line name and the totals check can see them.
        case lenient
    }

    static let strictPrice = RX(#"^\$?\s?([0-9]{1,3}(?:,[0-9]{3})*\.[0-9]{2})$|^(N/?C|INCL|NO CHARGE)$"#, caseInsensitive: true)
    static let skip = RX(#"total|odometer|recommended maintenance|interval service|services suggested|prices do not|^\W*$"#, caseInsensitive: true)
    static let leadersOnly = RX(#"^[.·…\s]+$"#)
    static let leaderTail = RX(#"\s*(?:[.·…]\s*){3,}.*$"#)
    static let bullet = RX(#"^[•\-–]\s*"#)
    static let roundBullet = RX(#"^[•·]"#)
    static let gluedPrice = RX(#"[\s.](\$?\s?[0-9]{1,3}(?:,[0-9]{3})*\.[0-9]{2}|N/C|INCL|NO CHARGE)$"#)

    static func isPrice(_ text: String, _ mode: PriceTokens) -> Bool {
        let t = text.trimmingCharacters(in: .whitespacesAndNewlines)
        if strictPrice.test(t) { return true }
        guard mode == .lenient else { return false }
        switch Price.parse(t).flag {
        case .ok, .free, .repaired, .partial, .noDecimal: return true
        case .missing, .unreadable: return false
        }
    }

    /// Stable sort by key (ties keep input order, like Python's sorted).
    static func stableOrder(_ n: Int, _ key: (Int) -> Double) -> [Int] {
        (0..<n).sorted { a, b in
            let ka = key(a), kb = key(b)
            return ka != kb ? ka < kb : a < b
        }
    }

    public static func rows(_ observations: [Observation], prices mode: PriceTokens = .lenient) -> [Row] {
        let items = observations.filter { $0.conf >= 0.3 }
        var isPriceItem = [Bool](repeating: false, count: items.count)
        for (i, it) in items.enumerated() where it.x > 0.55 && isPrice(it.text, mode) { isPriceItem[i] = true }
        let prices = items.indices.filter { isPriceItem[$0] }.map { items[$0] }
        let leftIdx = items.indices.filter { !isPriceItem[$0] && !leadersOnly.test(items[$0].text) }
        let left = stableOrder(leftIdx.count) { -items[leftIdx[$0]].y }.map { items[leftIdx[$0]] }

        struct Name { var y: Double; var x: Double; var parts: [Observation] }
        var names: [Name] = []
        for it in left {
            if let last = names.last, abs(last.y - it.y) < 0.008 + 0.03 * abs(last.x - it.x) {
                names[names.count - 1].parts.append(it)
            } else {
                names.append(Name(y: it.y, x: it.x, parts: [it]))
            }
        }

        func distance(_ p: Observation, _ n: Name, _ slope: Double) -> Double { abs(p.y - (n.y + slope * (p.x - n.x))) }
        var slope = 0.0
        if !prices.isEmpty && !names.isEmpty {
            func cost(_ s: Double) -> Double {
                prices.reduce(0.0) { acc, p in acc + (names.map { distance(p, $0, s) }.min() ?? 1) }
            }
            var best = Double.infinity
            for k in -40...40 {
                let s = Double(k) / 1000
                let c = cost(s)
                if c < best { best = c; slope = s }
            }
        }

        let N = stableOrder(names.count) { -names[$0].y }
        let P = stableOrder(prices.count) { -(prices[$0].y - slope * prices[$0].x) }
        let gap = 0.02
        var dp = [[Double]](repeating: [Double](repeating: .infinity, count: P.count + 1), count: N.count + 1)
        var bt = [[Character?]](repeating: [Character?](repeating: nil, count: P.count + 1), count: N.count + 1)
        dp[0][0] = 0
        for a in 0...N.count {
            for b in 0...P.count {
                if a > 0 && dp[a - 1][b] + gap < dp[a][b] { dp[a][b] = dp[a - 1][b] + gap; bt[a][b] = "n" }
                if b > 0 && dp[a][b - 1] + gap < dp[a][b] { dp[a][b] = dp[a][b - 1] + gap; bt[a][b] = "p" }
                if a > 0 && b > 0 {
                    let d = distance(prices[P[b - 1]], names[N[a - 1]], slope)
                    if d < gap && dp[a - 1][b - 1] + d < dp[a][b] { dp[a][b] = dp[a - 1][b - 1] + d; bt[a][b] = "m" }
                }
            }
        }
        var assign: [Int: Observation] = [:]
        var a = N.count, b = P.count
        while a > 0 || b > 0 {
            switch bt[a][b] {
            case "m": assign[N[a - 1]] = prices[P[b - 1]]; a -= 1; b -= 1
            case "n": a -= 1
            default: b -= 1
            }
        }

        var out: [Row] = []
        for (ni, n) in names.enumerated() {
            let parts = stableOrder(n.parts.count) { n.parts[$0].x }.map { n.parts[$0] }
            var name = parts.map(\.text).joined(separator: " ")
            name = leaderTail.replace(name, with: "")
            let bulleted = roundBullet.test(name.trimmingCharacters(in: .whitespaces))
            name = bullet.replace(name, with: "").trimmingCharacters(in: .whitespacesAndNewlines)
            var token = assign[ni].map { $0.text.trimmingCharacters(in: .whitespacesAndNewlines) }
            if token == nil, let g = gluedPrice.groups(name), let r = gluedPrice.firstRange(name), let price = g[1] {
                token = price
                name = String(name[..<r.lowerBound])
                while let last = name.last, last == " " || last == "." { name.removeLast() }
            }
            if skip.test(name) || name.unicodeScalars.count < 3 { continue }
            out.append(Row(text: name, priceToken: token, y: n.y, bulleted: bulleted))
        }
        return out
    }

    /// Rows -> sheet lines with prices in integer cents ("l00", "l01", ...).
    public static func sheetLines(_ rows: [Row]) -> [SheetLine] {
        rows.enumerated().map { i, r in SheetLine(lineId: String(format: "l%02d", i), text: r.text, priceToken: r.priceToken ?? "") }
    }
}
