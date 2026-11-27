import Foundation
import Testing
@testable import CCCore

@Suite struct CardDocTests {
    func restDoc(_ cardJSON: String, make: String = "Lexus", model: String = "RX 350", year: Int = 2024, mileage: Int = 20000,
                 verified: Bool = true) -> Data {
        let doc: [String: Any] = ["name": "projects/p/databases/(default)/documents/cards/x", "fields": [
            "card_json": ["stringValue": cardJSON], "make": ["stringValue": make], "model": ["stringValue": model],
            "year": ["integerValue": String(year)], "mileage": ["integerValue": String(mileage)],
            "card_model": ["stringValue": "gemini-4-hydrogen"], "card_version": ["integerValue": "1"],
            "verified": ["booleanValue": verified], "created_at": ["integerValue": "1764000000000"]]]
        return try! JSONSerialization.data(withJSONObject: doc)
    }

    func lexusJSON() throws -> String {
        try String(contentsOf: Fixtures.root.appendingPathComponent("cards/lexus_rx-350_2024_20000.json"), encoding: .utf8)
    }

    @Test func readsAVerifiedCardForItsKey() throws {
        let c = try #require(CardDoc.fromREST(key: "lexus_rx-350_2024_20000", json: restDoc(try lexusJSON())))
        #expect(c.verified)
        #expect(c.card.items.count == 5)
        #expect(c.cardModel == "gemini-4-hydrogen")
    }

    @Test func refusesAWrongKeyMismatchedFieldsOrJunk() throws {
        let j = try lexusJSON()
        #expect(CardDoc.fromREST(key: "lexus_rx-350_2024_30000", json: restDoc(j)) == nil)
        #expect(CardDoc.fromREST(key: "lexus_rx-350_2024_20000", json: restDoc(j, mileage: 30000)) == nil)
        #expect(CardDoc.fromREST(key: "lexus_rx-350_2024_20000", json: restDoc(j, make: "Toyota")) == nil)
        #expect(CardDoc.fromREST(key: "lexus_rx-350_2024_20000", json: restDoc("{not json")) == nil)
        #expect(CardDoc.fromREST(key: "lexus_rx-350_2024_20000", json: restDoc(String(repeating: " ", count: 24001) + j)) == nil)
        #expect(CardDoc.fromREST(key: "lexus_rx-350_2024_20000", json: Data("{}".utf8)) == nil)
        // unverified flag is kept as is
        #expect(CardDoc.fromREST(key: "lexus_rx-350_2024_20000", json: restDoc(j, verified: false))?.verified == false)
    }
}

@Suite struct SheetTotalTests {
    func observations(_ name: String) throws -> [Rows.Observation] {
        let d = try Data(contentsOf: Fixtures.root.appendingPathComponent("vision/\(name).json"))
        let obj = try JSONSerialization.jsonObject(with: d) as! [String: Any]
        return (obj["items"] as! [[String: Any]]).map {
            Rows.Observation(text: $0["text"] as! String, x: ($0["x"] as! NSNumber).doubleValue,
                             y: ($0["y"] as! NSNumber).doubleValue, conf: ($0["conf"] as! NSNumber).doubleValue)
        }
    }

    @Test(arguments: [("main-lexus_rx350_2024_20000_s0", "$1,486.78"), ("main-subaru_all_2024_24000_s1", "$1,929.92"),
                      ("main-toyota_rav4_2024_30000_s2", "$2,301.33"), ("heldout-subaru_all_2024_30000_s1", "$1,663.91")])
    func readsThePrintedTotal(name: String, total: String) throws {
        #expect(Rows.printedTotal(try observations(name)) == total)
    }

    @Test func noTotalLabelMeansNoTotal() throws {
        // OCR lost "Menu Total:" on this photo; a loose amount alone is not taken as the total
        #expect(Rows.printedTotal(try observations("main-lexus_rx350_2024_20000_s2")) == nil)
    }

    @Test func totalNeedsAnAmountOnTheSameLine() {
        let obs = [Rows.Observation(text: "Menu Total:", x: 0.5, y: 0.17, conf: 1),
                   Rows.Observation(text: "$99.00", x: 0.86, y: 0.30, conf: 1)]
        #expect(Rows.printedTotal(obs) == nil)
    }

    @Test func footerBelowTheTotalIsDropped() {
        let obs = [Rows.Observation(text: "Tire rotation", x: 0.05, y: 0.40, conf: 1), Rows.Observation(text: "$39.95", x: 0.86, y: 0.40, conf: 1),
                   Rows.Observation(text: "Menu Total:", x: 0.5, y: 0.20, conf: 1), Rows.Observation(text: "$39.95", x: 0.86, y: 0.20, conf: 1),
                   Rows.Observation(text: "Services suggeste are this dealers recommendations. Pric3s exclude tax.", x: 0.06, y: 0.05, conf: 1)]
        let ordered = Rows.measurementOrder(obs)
        let all = Rows.rows(ordered)
        #expect(all.map(\.text).contains { $0.hasPrefix("Services suggeste") })   // the footer survives the grouping rules…
        let total = Rows.printedTotalLine(ordered)
        #expect(total?.token == "$39.95")
        let kept = Rows.dropBelowTotal(all, total: total)
        #expect(kept.map(\.text) == ["Tire rotation"])                              // …and is cut by the total line
        #expect(Rows.dropBelowTotal(all, total: nil).count == all.count)
    }

    @Test func aServiceNamedTotalIsNotTheTotalLabel() {
        let obs = [Rows.Observation(text: "Total care package", x: 0.05, y: 0.40, conf: 1), Rows.Observation(text: "$99.00", x: 0.86, y: 0.40, conf: 1)]
        #expect(Rows.printedTotal(obs) == nil)
    }

    /// A damaged amount on the lowest total line still marks where the services end, but gives nothing to check against.
    @Test func damagedTotalStillEndsTheServices() {
        let obs = [Rows.Observation(text: "Menu Total:", x: 0.69, y: 0.373, conf: 1), Rows.Observation(text: "$ 672.00", x: 0.84, y: 0.375, conf: 1),
                   Rows.Observation(text: "Shop Charges:", x: 0.665, y: 0.352, conf: 1), Rows.Observation(text: "$ 78.29", x: 0.85, y: 0.355, conf: 1),
                   Rows.Observation(text: "TOTAL:", x: 0.716, y: 0.274, conf: 1), Rows.Observation(text: "$ 801.0û", x: 0.834, y: 0.277, conf: 1)]
        let ordered = Rows.measurementOrder(obs)
        let total = Rows.printedTotalLine(ordered)
        #expect(total?.y == 0.274)
        #expect(total?.token == nil)
        #expect(Rows.printedTotal(ordered) == nil)
        let lay = Rows.layout(Rows.dropBelowTotal(Rows.rows(ordered), total: total))
        #expect(lay.charges.map(\.text) == ["Shop Charges:"])
    }

    @Test func theLowestTotalLabelWins() {
        let obs = [Rows.Observation(text: "Subtotal", x: 0.5, y: 0.30, conf: 1), Rows.Observation(text: "$100.00", x: 0.86, y: 0.30, conf: 1),
                   Rows.Observation(text: "TOTAL", x: 0.5, y: 0.20, conf: 1), Rows.Observation(text: "$107.00", x: 0.86, y: 0.20, conf: 1)]
        #expect(Rows.printedTotal(obs) == "$107.00")
    }

    /// The sheet whose prices slid by one line (s2) is flagged; sheets read correctly are not.
    @Test func priceShiftIsSuspectedOnTheShiftedSheetOnly() throws {
        func lines(_ name: String) throws -> [SheetLine] {
            Rows.sheetLines(Rows.rows(Rows.measurementOrder(try observations(name)), prices: .strict))
        }
        #expect(Rows.priceShiftSuspected(try lines("main-lexus_rx350_2024_20000_s2")))
        for name in ["main-lexus_rx350_2024_20000_s0", "main-subaru_all_2024_24000_s1", "main-toyota_rav4_2024_30000_s2",
                     "heldout-subaru_all_2024_30000_s1"] {
            #expect(!Rows.priceShiftSuspected(try lines(name)), "\(name)")
        }
        let few = [SheetLine(lineId: "a", text: "x", priceToken: ""), SheetLine(lineId: "b", text: "y", priceToken: "$1.00")]
        #expect(!Rows.priceShiftSuspected(few))
    }

    /// A sheet that prints only a total (no price on each line), bullets for services, and charges between the totals.
    @Test func bulletSheetWithoutLinePricesAndCharges() throws {
        func o(_ t: String, _ x: Double, _ y: Double) -> Rows.Observation { Rows.Observation(text: t, x: x, y: y, conf: 1) }
        let obs = [o("Customer:", 0.20, 0.90), o("Model: RX 350", 0.22, 0.88), o("PREFERRED SERVICE", 0.20, 0.82),
                   o("• REPLACE Engine Oil and Oil Filter", 0.22, 0.80), o("• INSTALL Premium Engine Oil Conditioner", 0.22, 0.78),
                   o("• REPLACE Cabin Filter, Incl.", 0.22, 0.76), o("Sanitizer (EPA Registered)", 0.24, 0.745),
                   o("• PERFORM Tire Rotation", 0.22, 0.72),
                   o("Menu Total:", 0.72, 0.42), o("$ 672.00", 0.83, 0.42), o("Shop Charges:", 0.70, 0.40), o("$ 78.29", 0.84, 0.40),
                   o("Tax:", 0.76, 0.385), o("$ 48.77", 0.84, 0.385), o("Fees:", 0.75, 0.37), o("$ 1.99", 0.84, 0.37),
                   o("TOTAL:", 0.71, 0.35), o("$ 801.05", 0.83, 0.35), o("ACCEPTED", 0.09, 0.25)]
        let ordered = Rows.measurementOrder(obs)
        let total = Rows.printedTotalLine(ordered)
        #expect(total?.token == "$ 801.05")                     // the lowest total label wins (TOTAL, not Menu Total)
        let lay = Rows.layout(Rows.dropBelowTotal(Rows.rows(ordered), total: total))
        #expect(lay.service.map(\.text) == ["REPLACE Engine Oil and Oil Filter", "INSTALL Premium Engine Oil Conditioner",
                                            "REPLACE Cabin Filter, Incl. Sanitizer (EPA Registered)", "PERFORM Tire Rotation"])
        #expect(lay.charges.map(\.text) == ["Shop Charges:", "Tax:", "Fees:"])
        #expect(lay.dropped == 3)                                 // Customer:, Model: RX 350, PREFERRED SERVICE
        let service = Rows.sheetLines(lay.service)
        #expect(Rows.unpricedSheet(service))
        let charges = Rows.chargeLines(lay.charges)
        #expect(charges.map(\.lineId) == ["c00", "c01", "c02"])
        #expect(charges.compactMap(\.priceCents) == [7829, 4877, 199])
        #expect(!Rows.priceShiftSuspected(service))               // nothing priced, so no shift to suspect
    }

    @Test func sheetsWithoutBulletsAreLeftAsTheyAre() throws {
        for name in ["main-lexus_rx350_2024_20000_s0", "main-toyota_rav4_2024_30000_s2", "heldout-subaru_all_2024_30000_s1"] {
            let rows = Rows.rows(Rows.measurementOrder(try observations(name)))
            let lay = Rows.layout(rows)
            #expect(lay.service == rows, "\(name)")
            #expect(lay.charges.isEmpty && lay.dropped == 0, "\(name)")
            #expect(!Rows.unpricedSheet(Rows.sheetLines(rows)), "\(name)")
        }
        #expect(!Rows.isCharge("Admin & processing fee"))
        #expect(!Rows.isCharge("Digital service fee"))
        #expect(Rows.isCharge("Shop Supplies:"))
        #expect(Rows.isCharge("SALES TAX"))
    }

    @Test func measurementOrderIsLeftToRightAndStable() {
        let obs = [Rows.Observation(text: "b", x: 0.5, y: 0.1, conf: 1), Rows.Observation(text: "a", x: 0.1, y: 0.2, conf: 1),
                   Rows.Observation(text: "c", x: 0.5, y: 0.3, conf: 1)]
        #expect(Rows.measurementOrder(obs).map(\.text) == ["a", "b", "c"])
    }

    /// The sheet total the app shows on the sample sheet adds up: lines grouped from the fixture observations,
    /// summed by code, match the printed total.
    @Test func sampleSheetAddsUpToItsPrintedTotal() throws {
        let obs = Rows.measurementOrder(try observations("main-lexus_rx350_2024_20000_s0"))
        let lines = Rows.sheetLines(Rows.rows(obs, prices: .lenient))
        let priced = lines.map { Totals.PricedLine($0, label: .unknown) }
        let r = Totals.compute(priced, printed: Totals.printedCents(Rows.printedTotal(obs)))
        #expect(lines.count == 12)
        #expect(r.check == .match)
        #expect(r.menuCents == 148678)
    }
}
