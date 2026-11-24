import Foundation

/// What may leave the phone (same rules as web/core/src/privacy.ts). Header lines of a repair order (customer, VIN,
/// RO, advisor, contact, odometer) are dropped before routing and never sent; inside a service line a VIN, an e-mail
/// address or a phone number is replaced by a mark; the cloud request is checked once more right before sending.
public enum Privacy {
    static let vinSource = #"\b[A-HJ-NPR-Z0-9]{17}\b"#
    static let emailSource = #"[A-Za-z0-9._%+-]+@[A-Za-z0-9.-]+\.[A-Za-z]{2,}"#
    static let phoneSource = #"(?:\+?1[\s.-]?)?(?:\(\d{3}\)|\b\d{3})[\s.-]?\d{3}[\s.-]\d{4}\b"#
    static let vin = RX(vinSource, caseInsensitive: true)
    static let email = RX(emailSource)
    static let phone = RX(phoneSource)
    static let vinOnly = RX("^(?:\(vinSource))$", caseInsensitive: true)
    static let emailOnly = RX("^(?:\(emailSource))$")
    static let phoneOnly = RX("^(?:\(phoneSource))$")
    static let separators = RX(#"[\s:#.,;()\-–]+"#)
    static let header: [RX] = [
        RX(#"^(?:customer|cust\.?)\b(?:\s*name)?\s*[:#\-–]?\s*\S"#, caseInsensitive: true),
        RX(#"^(?:owner|name)\b\s*[:#\-–]\s*\S"#, caseInsensitive: true),
        RX(#"\bvin\b\s*(?:#|no\.?)?\s*[:#.]?\s*(?=[A-HJ-NPR-Z]*\d)[A-HJ-NPR-Z0-9]{6,17}\b"#, caseInsensitive: true),
        RX(#"^(?:r\.?\s?o\.?|repair\s+order)(?:\s*#|\s*no\.?|\s*number)?\s*[:#]?\s*\d"#, caseInsensitive: true),
        RX(#"\b(?:service\s+)?advisor\s*[:#\-–]"#, caseInsensitive: true),
        RX(#"^(?:phone|tel|cell|mobile)\b\.?\s*[:#]?\s*[\d(+]"#, caseInsensitive: true),
        RX(#"^(?:e-?mail)\s*[:#]"#, caseInsensitive: true),
        RX(#"^(?:address|addr\.?)\s*[:#]"#, caseInsensitive: true),
        RX(#"^(?:license(?:\s+plate)?|plate|tag)\s*(?:#|no\.?)?\s*[:#]?\s*(?=[A-Z]*\d)[A-Z0-9]{2,}"#, caseInsensitive: true),
        RX(#"^(?:odometer|odo|mileage\s+(?:in|out)|miles\s+in)\b"#, caseInsensitive: true),
        RX(#"^date\s*[:#]"#, caseInsensitive: true),
    ]

    static func isVin(_ s: String) -> Bool {
        s.contains(where: \.isNumber) && s.contains(where: { $0.isASCII && $0.isLetter })
    }

    /// True for a header field of the repair order (not a service line).
    public static func isHeaderLine(_ text: String) -> Bool {
        let t = text.trimmingCharacters(in: .whitespacesAndNewlines)
        if header.contains(where: { $0.test(t) }) { return true }
        let bare = separators.replace(t, with: "")
        if vinOnly.test(bare) && isVin(bare) { return true }
        if emailOnly.test(t) { return true }
        return phoneOnly.test(t)
    }

    /// Replaces a VIN, an e-mail address and a phone number inside a service line.
    public static func redact(_ text: String) -> String {
        var s = vin.replace(text) { isVin($0) ? "[VIN]" : $0 }
        s = email.replace(s, with: "[EMAIL]")
        return phone.replace(s, with: "[PHONE]")
    }

    public enum Leak: Error, Equatable { case vin, email, phone }

    /// Throws if a VIN, an e-mail address or a phone number is in the text about to leave the phone.
    public static func assertNothingPersonal(_ body: String) throws {
        if vin.all(body).contains(where: isVin) { throw Leak.vin }
        if email.test(body) { throw Leak.email }
        if phone.test(body) { throw Leak.phone }
    }

    public static func splitHeader(_ lines: [Line]) -> (service: [Line], header: [Line]) {
        var service: [Line] = []
        var header: [Line] = []
        for l in lines {
            if isHeaderLine(l.text) { header.append(l) } else { service.append(l) }
        }
        return (service, header)
    }
}
