import Foundation

/// Price tokens -> integer cents, by code (same rules as web/core/src/price.ts). The amount is never guessed:
/// "1995" for $19.95 keeps the printed value with flag noDecimal; lost cents keep a range (flag partial). The sheet
/// total check may resolve both against the printed total.
public enum Price {
    public struct Parsed: Equatable, Sendable {
        public var cents: Int?
        public var flag: PriceFlag
        public var min: Int?
        public var max: Int?
    }

    static let free = RX(#"^(n\/?c|incl\.?|included|no\s*charge|free)$"#, caseInsensitive: true)
    /// Dollars: ASCII digits only, at most 9 of them (a longer number is a barcode or a part number, not a price).
    static let dollarsSource = #"([0-9]{1,3}(?:,[0-9]{3}){1,2}|[0-9]{1,9})"#
    static let money = RX("^\(dollarsSource)\\.([0-9]{2})$")
    static let integer = RX("^\(dollarsSource)$")
    static let oneCentDigit = RX("^\(dollarsSource)\\.([0-9])$")
    static let noCents = RX("^\(dollarsSource)\\.$")
    static let parens = RX(#"^\(.*\)$"#)
    static let dollarSign = RX(#"^\$\s*"#)
    static let trailingNonASCII = RX(#"[^\x{00}-\x{7F}]+$"#)
    static let trailingPunct = RX(#"[.,:;'`·]+$"#)
    static let leadingPunct = RX(#"^[.,:;'`·]+"#)
    static let lookalikeToken = RX(#"^[0-9OoIl|!SsBZ.,\s]+$"#)
    /// A dollar sign read as the letter S ("S1,144.80"): in a price column a leading S before a digit is "$", not "5".
    static let dollarAsS = RX(#"^[Ss]\s?(?=[0-9])"#)
    static let digit = RX(#"[0-9]"#)
    static let decimalComma = RX(#"^([0-9]+),([0-9]{2})$"#)
    static let spaceDecimal = RX(#"^([0-9]{1,4}) ([0-9]{2})$"#)
    static let lookalike: [Character: Character] = ["O": "0", "o": "0", "I": "1", "l": "1", "|": "1", "!": "1", "S": "5", "s": "5", "B": "8", "Z": "2"]

    static func dollars(_ s: String) -> Int { Int(s.replacingOccurrences(of: ",", with: "")) ?? 0 }

    public static func parse(_ raw: String) -> Parsed {
        var s = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        if s.isEmpty { return Parsed(cents: nil, flag: .missing) }
        if free.test(s) { return Parsed(cents: 0, flag: .free) }
        var sign = 1
        if parens.test(s) {
            sign = -1
            s = String(s.dropFirst().dropLast()).trimmingCharacters(in: .whitespacesAndNewlines)
        }
        if s.hasPrefix("-") {
            sign = -1
            s = String(s.dropFirst()).trimmingCharacters(in: .whitespacesAndNewlines)
        }
        s = dollarSign.replace(s, with: "")
        func signed(_ c: Int) -> Int { c == 0 ? 0 : sign * c }

        if let g = money.groups(s) { return Parsed(cents: signed(dollars(g[1]!) * 100 + Int(g[2]!)!), flag: .ok) }

        var t = trailingNonASCII.replace(s, with: "")
        if let g = noCents.groups(t) {  // "79." — the cents were lost, not a stray dot
            let lo = dollars(g[1]!) * 100
            return partial(lo, lo + 99, sign)
        }
        t = trailingPunct.replace(t, with: "")
        t = leadingPunct.replace(t, with: "")
        t = dollarAsS.replace(t, with: "")
        if digit.test(t) && lookalikeToken.test(t) { t = String(t.map { lookalike[$0] ?? $0 }) }
        t = decimalComma.replace(t, with: "$1.$2", template: true)
        t = spaceDecimal.replace(t, with: "$1.$2", template: true)
        let repaired = t != s

        if let g = money.groups(t) { return Parsed(cents: signed(dollars(g[1]!) * 100 + Int(g[2]!)!), flag: repaired ? .repaired : .ok) }
        if let g = integer.groups(t) { return Parsed(cents: signed(dollars(g[1]!) * 100), flag: .noDecimal) }
        if let g = oneCentDigit.groups(t) {
            let lo = dollars(g[1]!) * 100 + Int(g[2]!)! * 10
            return partial(lo, lo + 9, sign)
        }
        if let g = noCents.groups(t) {
            let lo = dollars(g[1]!) * 100
            return partial(lo, lo + 99, sign)
        }
        return Parsed(cents: nil, flag: .unreadable)
    }

    static func partial(_ lo: Int, _ hi: Int, _ sign: Int) -> Parsed {
        sign < 0 ? Parsed(cents: nil, flag: .partial, min: -hi, max: -lo) : Parsed(cents: nil, flag: .partial, min: lo, max: hi)
    }

    /// "$1,234.50", "-$10.00".
    public static func format(_ cents: Int) -> String {
        let a = abs(cents)
        var whole = String(a / 100)
        var i = whole.count - 3
        while i > 0 {
            whole.insert(",", at: whole.index(whole.startIndex, offsetBy: i))
            i -= 3
        }
        return "\(cents < 0 ? "-" : "")$\(whole).\(String(format: "%02d", a % 100))"
    }
}

extension RX {
    /// Replace with a template that may use $1, $2.
    func replace(_ s: String, with template: String, template _: Bool) -> String {
        re.stringByReplacingMatches(in: s, range: NSRange(s.startIndex..., in: s), withTemplate: template)
    }
}
