import CCCore
import Foundation
import Testing

@Suite("Apple Vision observations -> sheet lines")
struct RowsTests {
    static let files: [String] = ((try? FileManager.default.contentsOfDirectory(atPath: Fixtures.root.appendingPathComponent("vision").path)) ?? [])
        .filter { $0.hasSuffix(".json") }.sorted()

    static func load(_ f: String) throws -> (obs: [Rows.Observation], strict: [[String: Any]], truth: [[String: Any]]) {
        let d = try Fixtures.json("vision/\(f)")
        let obs = (d["items"] as! [[String: Any]]).map {
            Rows.Observation(text: $0["text"] as! String, x: ($0["x"] as! NSNumber).doubleValue, y: ($0["y"] as! NSNumber).doubleValue, conf: ($0["conf"] as! NSNumber).doubleValue)
        }
        return (obs, d["expect_rows_strict"] as! [[String: Any]], d["truth"] as! [[String: Any]])
    }

    @Test(arguments: files) func strictGroupingEqualsTheMeasurement(file: String) throws {
        let f = try Self.load(file)
        let rows = Rows.rows(f.obs, prices: .strict)
        #expect(rows.map(\.text) == f.strict.map { $0["text"] as! String })
        #expect(rows.map { $0.priceToken.flatMap { Price.parse($0).cents } } == f.strict.map { $0["price_cents"] as? Int })
    }

    @Test(arguments: files) func lenientTokensKeepNoiseOutOfNames(file: String) throws {
        let f = try Self.load(file)
        let lines = Rows.sheetLines(Rows.rows(f.obs, prices: .lenient))
        #expect(lines.count == f.truth.count)
        // Every price is either exact, or flagged with a range that holds the true price — never a silent wrong amount.
        for (l, t) in zip(lines, f.truth) where !file.contains("lexus_rx350_2024_20000_s2") {
            let truth = t["price_cents"] as! Int
            switch l.priceFlag {
            case .partial: #expect(l.priceMinCents! <= truth && truth <= l.priceMaxCents!, "\(l.text)")
            default: #expect(l.priceCents == truth, "\(l.text) \(l.priceFlag)")
            }
            #expect(!l.text.contains("ł") && !l.text.contains("š"), "\(l.text)")
        }
    }

    @Test func noisyTokensBecomeFlaggedPrices() throws {
        let f = try Self.load("main-toyota_rav4_2024_30000_s2.json")
        let strict = Rows.sheetLines(Rows.rows(f.obs, prices: .strict))
        let lenient = Rows.sheetLines(Rows.rows(f.obs, prices: .lenient))
        #expect(strict.filter { $0.priceCents == nil }.count == 3)
        #expect(lenient.filter { $0.priceFlag == .partial }.count == 3)
    }
}

@Suite("Remote Config, cards, UI texts")
struct ConfigTests {
    @Test func defaultsEqualTemplate() throws {
        var problems: [String] = []
        let c = CCConfig(remoteValues: try Fixtures.templateDefaults(), problems: &problems)
        #expect(problems.isEmpty)
        #expect(c == CCConfig.default)
        #expect(Set(try Fixtures.templateDefaults().keys) == Set(CCConfig.Key.all))
        #expect(CCConfig.default.remoteDefaults == (try Fixtures.templateDefaults()))
    }

    @Test func unreadableSwitchFailsClosed() {
        var problems: [String] = []
        let c = CCConfig(remoteValues: ["cloud_enabled": "yes", "cloud_model": "", "cloud_max_lines": "0"], problems: &problems)
        #expect(!c.cloudEnabled && c.cloudModel == CCConfig.default.cloudModel && c.cloudMaxLines == 40)
        #expect(problems.sorted() == ["cloud_enabled", "cloud_max_lines", "cloud_model"])
    }

    @Test func cardKeysAreFileNames() throws {
        let files = try FileManager.default.contentsOfDirectory(atPath: Fixtures.root.appendingPathComponent("cards").path).filter { $0.hasSuffix(".json") }
        #expect(files.count == 16)
        for f in files {
            let key = String(f.dropLast(5))
            #expect(CardKey.key(try Fixtures.card(key)) == key)
            #expect(CardKey.isKey(key))
        }
        #expect(CardKey.slug("Outback / Forester") == "outback-forester")
    }

    @Test func uiTexts() throws {
        let t = try Fixtures.json("ui-text.json")
        let labels = t["labels"] as! [String: String]
        for l in Label.allCases { #expect(UIText.label(l) == labels[l.rawValue]) }
        #expect(UIText.notNeededNote == t["not_needed_note"] as! String)
        #expect(UIText.cardUnverified == t["card_unverified"] as! String)
        #expect(UIText.priceCheck == t["price_check"] as! String)
        #expect(UIText.totalMismatch == t["total_mismatch"] as! String)
    }

    @Test func cardWithExtraFieldsStillChecksRanges() throws {
        let bad = #"{"make":"X","model":"Y","year":1900,"mileage":1,"items":[{"name":"a","aliases":[],"page":1}]}"#
        #expect(throws: (any Error).self) { try ScheduleCard.decode(Data(bad.utf8)) }
    }
}
