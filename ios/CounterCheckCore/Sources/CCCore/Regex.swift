import Foundation

/// Thin NSRegularExpression helpers; patterns are the same strings as in web/core.
struct RX: @unchecked Sendable {
    let re: NSRegularExpression

    init(_ pattern: String, caseInsensitive: Bool = false) {
        re = try! NSRegularExpression(pattern: pattern, options: caseInsensitive ? [.caseInsensitive] : [])
    }

    private func range(_ s: String) -> NSRange { NSRange(s.startIndex..., in: s) }

    func test(_ s: String) -> Bool { re.firstMatch(in: s, range: range(s)) != nil }

    /// Replaces every match (anchored patterns match once).
    func replace(_ s: String, with template: String) -> String {
        re.stringByReplacingMatches(in: s, range: range(s), withTemplate: NSRegularExpression.escapedTemplate(for: template))
    }

    func replace(_ s: String, _ f: (String) -> String) -> String {
        var out = ""
        var last = s.startIndex
        for m in re.matches(in: s, range: range(s)) {
            guard let r = Range(m.range, in: s) else { continue }
            out += s[last..<r.lowerBound]
            out += f(String(s[r]))
            last = r.upperBound
        }
        return out + s[last...]
    }

    func all(_ s: String) -> [String] {
        re.matches(in: s, range: range(s)).compactMap { Range($0.range, in: s).map { String(s[$0]) } }
    }

    /// Capture groups of the first match (nil for a group that did not take part).
    func groups(_ s: String) -> [String?]? {
        guard let m = re.firstMatch(in: s, range: range(s)) else { return nil }
        return (0..<m.numberOfRanges).map { i in Range(m.range(at: i), in: s).map { String(s[$0]) } }
    }

    /// Start of the first match.
    func firstRange(_ s: String) -> Range<String.Index>? {
        guard let m = re.firstMatch(in: s, range: range(s)) else { return nil }
        return Range(m.range, in: s)
    }
}
