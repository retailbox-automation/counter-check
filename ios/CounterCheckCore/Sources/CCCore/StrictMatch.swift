import Foundation

/// Strict card matcher: code, no model, no add-on word list. A line is ON_SCHEDULE only when it names a DUE NOW item
/// of the card (its name or an alias) and nothing else, apart from neutral words (verbs, oil grade, quantity, operation
/// codes, dealer marketing). Port of the measured matcher; shared/fixtures/strict-match.jsonl holds its answers on
/// 1 536 sheet lines and this port must agree with every one (same as web/core/src/strictMatch.ts).
public enum StrictMatch {
    static let neutral: Set<String> = Set("""
    replace replacement r&r change chg changed perform install service svc services new set of the a and & w with
    synthetic syn full semi blend conventional oil-grade qt qts quart quarts up to 4 four all wheel wheels per spec
    recommended factory mfr mfr. suggested due now maint maintenance scheduled interval
    """.split(whereSeparator: { $0.isWhitespace }).map(String.init))
    static let marketing = RX(#"\((recommended|mfr\.? suggested)\)|-\s*factory recommended|\*?due now\*?"#, caseInsensitive: true)
    static let opcode = RX(#"^[A-Z]{0,4}-?\d{1,3}\s+"#)
    static let grade = RX(#"\b[0o]w-?\d{2}\b|\b\d{1,2}w-?\d{2}\b"#, caseInsensitive: true)
    static let priceTail = RX(#"\$?\d+[.,]\d{2}.*$"#)
    static let token = RX(#"[a-z0-9&/]+"#)

    public static func tokens(_ s: String) -> [String] {
        var t = marketing.replace(s, with: " ")
        t = opcode.replace(t.trimmingCharacters(in: .whitespacesAndNewlines), with: "")
        t = grade.replace(t.lowercased(), with: " ")
        t = priceTail.replace(t, with: " ")
        var out: [String] = []
        for tok in token.all(t) {
            if tok.contains("/") && tok != "r&r" && tok != "a/c" {
                out += tok.split(separator: "/").map(String.init)
            } else {
                out.append(tok)
            }
        }
        return out
    }

    /// Generic aliases by kind of DUE NOW item, written and reviewed by hand (not by a model) for the dealer wordings
    /// the cards built by the cloud model miss ("Lube oil & filter svc", "Eng oil & filt R&R", "MPI - courtesy",
    /// "Courtesy check-over"). They are added only to a card item whose own name says what it is, and the strict rule
    /// still holds: nothing but these words and neutral words may be in the line. See shared/fixtures/strict-match-kind-aliases.json.
    public static let oilAndFilterAliases = ["oil filter", "engine oil filter", "motor oil filter", "eng oil filt", "oil fltr",
                                             "lube oil filter", "oil filt", "engine oil", "motor oil", "oil service",
                                             "express oil service", "oil"]
    public static let inspectionAliases = ["mpi", "mpi courtesy", "multi point inspection", "multipoint inspection",
                                           "courtesy inspection", "courtesy check over", "vehicle health check",
                                           "report card inspection", "inspection"]
    static let inspectionsItem = RX(#"\binspections?\b"#, caseInsensitive: true)
    static let inspectOneThing = RX(#"inspect\s+\w"#, caseInsensitive: true)

    public static func kindAliases(_ item: CardItem) -> [String] {
        let n = item.name.lowercased()
        var out: [String] = []
        if n.contains("oil") && n.contains("filter") { out += oilAndFilterAliases }
        if inspectionsItem.test(n) && !inspectOneThing.test(n) { out += inspectionAliases }
        return out
    }

    /// The DUE NOW item the line names, or nil ("not sure"). `kindAliases: false` is the measured matcher exactly.
    public static func match(_ text: String, card: ScheduleCard, kindAliases useKind: Bool = true) -> String? {
        let lt = tokens(text)
        if lt.isEmpty { return nil }
        let lineSet = Set(lt)
        for item in card.items {
            for alias in [item.name] + item.aliases + (useKind ? kindAliases(item) : []) {
                let at = Set(tokens(alias)).subtracting(neutral)
                if at.isEmpty { continue }
                let rest = lt.filter { !at.contains($0) && !neutral.contains($0) }
                if rest.isEmpty && at.isSubset(of: lineSet) { return item.name }
            }
        }
        return nil
    }

    /// The card item with that name (exact, then case-insensitive).
    public static func findItem(_ items: [CardItem], name: String) -> CardItem? {
        items.first { $0.name == name }
            ?? items.first { $0.name.lowercased() == name.trimmingCharacters(in: .whitespaces).lowercased() }
    }
}

/// Firestore key of a card: {make}_{model}_{year}_{mileage}, each part a lowercase slug (year in the key).
public enum CardKey {
    public static func slug(_ s: String) -> String {
        var out = ""
        var dash = false
        for ch in s.lowercased().unicodeScalars {
            if ("a"..."z").contains(ch) || ("0"..."9").contains(ch) {
                if dash && !out.isEmpty { out += "-" }
                dash = false
                out.unicodeScalars.append(ch)
            } else {
                dash = true
            }
        }
        return out
    }

    public static func key(make: String, model: String, year: Int, mileage: Int) -> String {
        "\(slug(make))_\(slug(model))_\(year)_\(mileage)"
    }

    public static func key(_ c: ScheduleCard) -> String { key(make: c.make, model: c.model, year: c.year, mileage: c.mileage) }

    static let pattern = RX(#"^[a-z0-9-]{1,40}_[a-z0-9-]{1,60}_(19|20)[0-9]{2}_[0-9]{1,7}$"#)
    public static func isKey(_ k: String) -> Bool { pattern.test(k) }
}
