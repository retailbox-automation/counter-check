import Foundation

extension Rows {
    /// A charge printed under the service lines ("Shop Charges:", "Tax:", "Fees:") — not a service to check against the
    /// schedule. The whole line must be the label (a service such as "Admin & processing fee" is not one).
    static let chargeLabel = RX(#"^(shop\s+(charges?|supplies)|(sales\s+)?tax(es)?|fees?|environmental(\s+fees?)?|haz(mat|ardous)(\s+\w+)?\s+fees?|disposal\s+fees?|sub\s?-?total|discount)\s*[:.]?$"#,
                                caseInsensitive: true)

    public static func isCharge(_ text: String) -> Bool {
        chargeLabel.test(text.trimmingCharacters(in: .whitespacesAndNewlines))
    }

    public struct Layout: Sendable, Equatable {
        /// Service lines to check against the schedule.
        public var service: [Row]
        /// Charges printed under them (shop charges, tax, fees): grouped as fees by code, never sent anywhere.
        public var charges: [Row]
        /// Text that is not a service line on a sheet that marks its services with bullets (form labels, headings).
        public var dropped: Int
    }

    /// Sheets that mark service lines with round bullets ("• REPLACE Engine Oil and Oil Filter"): the bulleted rows and
    /// the priced rows are kept; an unpriced row without a bullet right under a bulleted one is its wrapped tail and is
    /// joined to it; other unpriced text (form labels such as "Model: RX 350", headings) is not a service line.
    /// Sheets without bullets are left as they are. Charges are taken out on every sheet.
    public static func layout(_ rows: [Row]) -> Layout {
        var kept: [Row] = []
        var dropped = 0
        if rows.filter(\.bulleted).count >= 3 {
            for r in rows {
                if r.bulleted || r.priceToken != nil {
                    kept.append(r)
                } else if let last = kept.last, last.bulleted, last.priceToken == nil, last.y - r.y < 0.025, !isCharge(r.text) {
                    kept[kept.count - 1].text += " " + r.text
                } else {
                    dropped += 1
                }
            }
        } else {
            kept = rows
        }
        return Layout(service: kept.filter { !isCharge($0.text) }, charges: kept.filter { isCharge($0.text) }, dropped: dropped)
    }

    /// Charges as sheet lines ("c00", "c01", …), kept apart from the service lines ("l00", …).
    public static func chargeLines(_ rows: [Row]) -> [SheetLine] {
        rows.enumerated().map { i, r in SheetLine(lineId: String(format: "c%02d", i), text: r.text, priceToken: r.priceToken ?? "") }
    }

    /// Most service lines have no price at all: the dealer printed only a total. The app then says so instead of
    /// drawing sums and asks the advisor to price each line.
    public static func unpricedSheet(_ service: [SheetLine]) -> Bool {
        guard service.count >= 2 else { return false }
        return service.filter { $0.priceFlag == .missing }.count * 2 >= service.count
    }
}
