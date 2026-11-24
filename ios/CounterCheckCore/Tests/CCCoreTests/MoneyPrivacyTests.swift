import CCCore
import Foundation
import Testing

@Suite("price tokens -> integer cents (shared/fixtures/prices.json)")
struct PriceTests {
    nonisolated(unsafe) static let cases: [[String: Any]] = (try? Fixtures.json("prices.json")["cases"] as? [[String: Any]]) ?? []

    @Test(arguments: 0..<cases.count) func price(i: Int) {
        let c = Self.cases[i]
        let p = Price.parse(c["in"] as! String)
        #expect(p.flag.rawValue == c["flag"] as! String, "\(c["in"]!)")
        #expect(p.cents == c["cents"] as? Int, "\(c["in"]!)")
        if let lo = c["min"] as? Int { #expect(p.min == lo && p.max == c["max"] as? Int, "\(c["in"]!)") }
    }

    @Test func format() {
        #expect(Price.format(123450) == "$1,234.50")
        #expect(Price.format(-1000) == "-$10.00")
        #expect(Price.format(5) == "$0.05")
    }
}

@Suite("sheet totals and the printed-total check (shared/fixtures/sheets-totals.json)")
struct TotalsTests {
    nonisolated(unsafe) static let all: [[String: Any]] = {
        guard let d = try? Fixtures.json("sheets-totals.json") else { return [] }
        return (d["sheets"] as! [[String: Any]]) + (d["tampered"] as! [[String: Any]])
    }()

    @Test(arguments: 0..<all.count) func sheet(i: Int) {
        let s = Self.all[i]
        let lines = (s["lines"] as! [[String: Any]]).map {
            Totals.PricedLine(SheetLine(lineId: $0["id"] as! String, text: $0["text"] as! String, priceToken: $0["price_token"] as! String),
                              label: Label(rawValue: $0["label"] as! String)!)
        }
        let t = Totals.compute(lines, printed: Totals.printedCents(s["printed_total"] as? String))
        let e = s["expect"] as! [String: Any]
        #expect(t.menuCents == e["menu_cents"] as! Int, "\(s["name"]!)")
        let by = e["by_label_cents"] as! [String: Int]
        #expect(Dictionary(uniqueKeysWithValues: t.byLabelCents.map { ($0.key.rawValue, $0.value) }) == by, "\(s["name"]!)")
        #expect(t.check.rawValue == e["check"] as! String, "\(s["name"]!)")
        let fixes = (e["fixes"] as! [[String: Any]]).map {
            Totals.Fix(lineId: $0["id"] as! String, fromCents: $0["from_cents"] as? Int, toCents: $0["to_cents"] as! Int,
                       reason: Totals.Fix.Reason(rawValue: $0["reason"] as! String)!)
        }
        #expect(t.fixes == fixes, "\(s["name"]!)")
        if let d = e["diff_cents"] as? Int { #expect(t.diffCents == d) }
        #expect(t.unpriced == (e["unpriced"] as? [String] ?? []), "\(s["name"]!)")
    }

    @Test func secondFixtureSet() throws {
        let sheets = try Fixtures.json("sheets-h2.json")["sheets"] as! [[String: Any]]
        #expect(sheets.count == 25)
        var diffs: [Int] = []
        for s in sheets {
            let lines = (s["lines"] as! [[String: Any]]).map {
                var l = SheetLine(lineId: $0["line_id"] as! String, text: "", priceToken: "")
                l.priceCents = $0["price_cents"] as? Int
                l.priceFlag = .ok
                return Totals.PricedLine(l, label: Label(rawValue: $0["label"] as! String)!)
            }
            let t = Totals.compute(lines, printed: s["printed_total_cents"] as? Int)
            let e = s["expect"] as! [String: Any]
            #expect(t.menuCents == e["menu_cents"] as! Int)
            #expect(Dictionary(uniqueKeysWithValues: t.byLabelCents.map { ($0.key.rawValue, $0.value) }) == e["by_label_cents"] as! [String: Int])
            #expect(t.check.rawValue == e["check"] as! String)
            if let d = t.diffCents { diffs.append(d) }
        }
        #expect(diffs == [9999])
    }

    @Test func twoWaysToAddUpNoRepair() {
        let lines = [("a", "1000", Label.addOn), ("b", "1000", .addOn), ("c", "5.00", .repairOrFee)].map {
            Totals.PricedLine(SheetLine(lineId: $0.0, text: "x", priceToken: $0.1), label: $0.2)
        }
        let t = Totals.compute(lines, printed: Totals.printedCents("$1,015.00"))
        #expect(t.check == .mismatch && t.fixes.isEmpty && t.menuCents == 200500)
    }
}

@Suite("privacy and the cloud request")
struct PrivacyCloudTests {
    @Test func rulesAndGoldenPrompts() throws {
        let g = try Fixtures.json("cloud-request.json")
        #expect(Cloud.rulesV2 == g["rules_v2"] as! String)
        for c in g["cases"] as! [[String: Any]] {
            let lines = (c["lines"] as! [[String: String]]).map { Line(id: $0["id"]!, text: $0["text"]!) }
            let r = try Cloud.buildRequest(card: try Fixtures.card(c["card"] as! String), lines: lines)
            #expect(r.prompt == c["expect_prompt"] as! String)
            #expect(r.sent == c["expect_sent"] as! [String])
            #expect(r.dropped == c["expect_dropped"] as! [String])
            #expect(r.bytesTotal == (c["expect_prompt"] as! String).utf8.count)
        }
    }

    @Test func headerAndRedaction() throws {
        let p = try Fixtures.json("privacy.json")
        for h in p["header"] as! [[String: Any]] {
            #expect(Privacy.isHeaderLine(h["text"] as! String) == h["header"] as! Bool, "\(h["text"]!)")
        }
        for r in p["redact"] as! [[String: String]] {
            #expect(Privacy.redact(r["in"]!) == r["out"]!)
        }
    }

    @Test func noVinNoNameInRequestOrLogs() async throws {
        let vin = "2T2BAMCA0RC000123"
        let lines = [Line(id: "h1", text: "Customer: Jane Q. Sample"), Line(id: "h2", text: "VIN: \(vin)"), Line(id: "h3", text: "RO# 48213   Advisor: Sam Example"),
                     Line(id: "a", text: "PKG B"), Line(id: "b", text: "Fuel system cleaning for \(vin)"), Line(id: "c", text: "Call jane.sample@example.com or 555-010-2299")]
        final class Box: @unchecked Sendable { var events: [LogEvent] = [] }
        let box = Box()
        let model = ScriptedModel("gemini-3.5-flash-lite", [.success([["n": 1, "label": "ADD_ON", "matched_item": ""]])])
        let r = await Route.onDevice(card: try Fixtures.card("lexus_rx-350_2024_20000"), lines: lines, device: nil, log: { box.events.append($0) })
        #expect(r.header == ["h1", "h2", "h3"])
        let out = await Route.askCloud(r, cloud: JSONCloudLabeler(model), log: { box.events.append($0) })
        let body = model.prompts[0]
        let logs = box.events.map { "\($0)" }.joined()
        for secret in [vin, "Jane", "Sample", "Sam Example", "48213", "jane.sample@example.com", "555-010-2299"] {
            #expect(!body.contains(secret))
            #expect(!logs.contains(secret))
        }
        #expect(body.contains("Fuel system cleaning for [VIN]"))
        #expect(out.cloud.request?.sent == ["a", "b", "c"])
        #expect(throws: Privacy.Leak.vin) { try Privacy.assertNothingPersonal("1. oil change \(vin)") }
        #expect(throws: Privacy.Leak.email) { try Privacy.assertNothingPersonal("1. a@b.co") }
        #expect(throws: Privacy.Leak.phone) { try Privacy.assertNothingPersonal("1. (555) 010-2299") }
    }

    @Test func answerParsing() throws {
        let data = try JSONSerialization.data(withJSONObject: [
            ["n": 1, "label": "ADD_ON", "matched_item": ""], ["n": 1, "label": "ON_SCHEDULE", "matched_item": "x"],
            ["n": 2, "label": "MAYBE", "matched_item": ""], ["n": 7, "label": "ADD_ON", "matched_item": ""], "junk",
            ["n": 3, "label": "UNCLEAR", "matched_item": ""], ["n": true, "label": "ADD_ON", "matched_item": ""],
        ] as [Any])
        let m = Cloud.parseAnswer(data, sent: ["a", "b", "c"])
        #expect(m == ["a": .init(label: .addOn, matchedItem: ""), "c": .init(label: .unclear, matchedItem: "")])
    }
}

@Suite("what never leaves the phone, and failures stay Not checked")
struct LeaveThePhoneTests {
    @Test func unpricedLineIsNotSent() async throws {
        let card = try Fixtures.card("lexus_rx-350_2024_20000")
        let sheet = [SheetLine(lineId: "n", text: "John Smith", priceToken: ""), SheetLine(lineId: "b", text: "PKG B", priceToken: "$49.95")]
        let r = await Route.onDevice(card: card, lines: sheet.map(Line.init), device: nil)
        let model = ScriptedModel("m", [.success([["n": 1, "label": "ADD_ON", "matched_item": ""]])])
        let out = await Route.askCloud(r, cloud: JSONCloudLabeler(model))
        #expect(out.cloud.request?.sent == ["b"] && out.cloud.request?.dropped == ["n"])
        #expect(!model.prompts[0].contains("John"))
        #expect(out.verdicts.first { $0.lineId == "n" } == LineVerdict(lineId: "n", label: .unknown, source: .none))
    }

    @Test func refusedRequestMakesNoCall() async throws {
        var card = try Fixtures.card("lexus_rx-350_2024_20000")
        card.items[0].aliases = ["Call 555-010-2299"]
        let r = await Route.onDevice(card: card, lines: [Line(id: "b", text: "PKG B")], device: nil)
        let model = ScriptedModel("m", [])
        let out = await Route.askCloud(r, cloud: JSONCloudLabeler(model))
        #expect(!out.cloud.called && (out.cloud.error ?? "").hasPrefix("refused"))
        #expect(model.prompts.isEmpty)
        #expect(out.verdicts == [LineVerdict(lineId: "b", label: .unknown, source: .none)])
    }

    @Test func negativeCapSendsNothing() async throws {
        let r = await Route.onDevice(card: try Fixtures.card("lexus_rx-350_2024_20000"), lines: [Line(id: "b", text: "PKG B")], device: nil)
        let model = ScriptedModel("m", [])
        let out = await Route.askCloud(r, cloud: JSONCloudLabeler(model), maxLines: -1)
        #expect(!out.cloud.called && model.prompts.isEmpty)
    }

    @Test func noMeasurementLineIsTakenForAHeader() throws {
        let rows = try Fixtures.jsonl("strict-match.jsonl")
        #expect(rows.filter { Privacy.isHeaderLine($0["text"] as! String) }.map { $0["id"] as! String } == [])
        let second = (try Fixtures.json("sheets-h2.json")["sheets"] as! [[String: Any]]).flatMap { $0["lines"] as! [[String: Any]] }
        #expect(second.filter { Privacy.isHeaderLine($0["text"] as! String) }.count == 0)
    }

    @Test func noCrashOnStrangeNumbers() {
        for t in ["１９.９５", "123456789012345678", "12345678901234567890", "٣٤.٥٠", "9999999999999999999999.99"] {
            #expect(Price.parse(t).flag == .unreadable, "\(t)")
        }
    }
}
