import Foundation

/// What may leave the phone (same rules as web/core/src/privacy.ts). Header lines of a repair order (customer, VIN,
/// RO, advisor, contact, odometer) are dropped before routing and never sent; inside a service line a VIN, an e-mail
/// address or a phone number is replaced by a mark; the cloud request is checked once more right before sending.
public enum Privacy {
    /// A VIN as OCR may read it: 17 letters and digits (O, I, Q included — OCR confuses them with 0 and 1).
    static let vinSource = #"\b[A-Z0-9]{17}\b"#
    static let emailSource = #"[A-Za-z0-9._%+-]+@[A-Za-z0-9.-]+\.[A-Za-z]{2,}"#
    static let phoneSource = #"(?:\+?1[\s.-]?)?(?:\([0-9]{3}\)|\b[0-9]{3})[\s.-]?[0-9]{3}[\s.-]?[0-9]{4}\b|\+[0-9][0-9\s().-]{7,}[0-9]"#
    /// "VIN" followed by something with a digit: "VIN: 1HG…", "VIN1HG…", "VIN 1HG CM826 …" (not "VIN etching").
    static let vinLabel = RX(#"\bvin(?=[\s:#.\-]*[A-Z0-9]*[0-9])"#, caseInsensitive: true)
    static let vin = RX(vinSource, caseInsensitive: true)
    static let email = RX(emailSource)
    static let phone = RX(phoneSource)
    static let vinOnly = RX("^(?:\(vinSource))$", caseInsensitive: true)
    static let emailOnly = RX("^(?:\(emailSource))$")
    static let phoneOnly = RX("^(?:\(phoneSource))$")
    static let separators = RX(#"[\s:#.,;()\-–]+"#)
    static let header: [RX] = [
        RX(#"^(?:customer|cust\.?)(?:\s+name)?\s*[:#\-–]\s*\S"#, caseInsensitive: true),
        RX(#"^customer\s+name\b"#, caseInsensitive: true),
        RX(#"^(?:owner|name)\b\s*[:#\-–]\s*\S"#, caseInsensitive: true),
        RX(#"^(?:bill(?:ed)?\s+to|sold\s+to|ship\s+to|attn\.?|(?:service\s+)?writer)\b\s*[:#\-–]?\s*\S"#, caseInsensitive: true),
        vinLabel,
        RX(#"^(?:ro|r\.\s?o\.?|repair\s+order)(?:\s*#|\s*no\.?|\s*number)?\s*[:#]?\s*[0-9]{3,}"#, caseInsensitive: true),
        RX(#"(?:^|\s)(?:service\s+)?advisor(?:\s*[:#]|\s+[-–]\s+)\s*\S"#, caseInsensitive: true),
        RX(#"^(?:phone|tel|cell|mobile)\b\.?\s*[:#]?\s*[0-9(+]"#, caseInsensitive: true),
        RX(#"^(?:e-?mail)\s*[:#]"#, caseInsensitive: true),
        RX(#"^(?:address|addr\.?)\s*[:#]"#, caseInsensitive: true),
        RX(#"^[0-9]{1,6}\s+(?:[A-Za-z0-9.'-]+\s+){0,4}(?:st|street|ave|avenue|rd|road|blvd|boulevard|dr|drive|ln|lane|way|ct|court|hwy|highway|pkwy|parkway|pl|place)\b"#, caseInsensitive: true),
        RX(#"\b[A-Z]{2}\s+[0-9]{5}(?:-[0-9]{4})?\b"#),
        RX(#"^(?:license(?:\s+plate)?|plate|tag)\s*(?:#|no\.?)?\s*[:#]?\s*(?=[A-Z]*[0-9])[A-Z0-9]{2,}"#, caseInsensitive: true),
        RX(#"^(?:odometer|odo|mileage\s+(?:in|out)|miles\s+in)\b"#, caseInsensitive: true),
        RX(#"^date\s*[:#]"#, caseInsensitive: true),
    ]

    /// A 17-character run counts as a VIN when it has at least 6 digits (a VIN ends in a serial number; words
    /// glued together by OCR, like "LEX77Tirerotation", do not).
    static func isVin(_ s: String) -> Bool {
        s.unicodeScalars.filter { ("0"..."9").contains($0) }.count >= 6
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
        if vin.all(body).contains(where: isVin) || vinLabel.test(body) { throw Leak.vin }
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
