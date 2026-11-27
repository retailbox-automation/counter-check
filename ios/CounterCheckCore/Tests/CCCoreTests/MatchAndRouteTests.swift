import CCCore
import Foundation
import Testing

@Suite("strict card matcher — same answers as the measured matcher on 1 536 sheet lines")
struct StrictMatchTests {
    @Test func agreesOnEveryLine() throws {
        let rows = try Fixtures.jsonl("strict-match.jsonl")
        #expect(rows.count == 1536)
        var wrong: [String] = []
        for r in rows {
            let got = StrictMatch.match(r["text"] as! String, card: try Fixtures.card(r["card"] as! String), kindAliases: false)
            if got != r["expect"] as? String { wrong.append(r["id"] as! String) }
        }
        #expect(wrong == [])
    }

    /// With the kind aliases only the listed lines change, each to a DUE NOW item, and each is truly ON_SCHEDULE.
    @Test func kindAliasesChangeOnlyListedLines() throws {
        let rows = try Fixtures.jsonl("strict-match.jsonl")
        let fx = try Fixtures.json("strict-match-kind-aliases.json")
        let changed = fx["changed"] as! [String: String]
        #expect(changed.count == 45)
        var wrong: [String] = []
        for r in rows {
            let id = r["id"] as! String
            let got = StrictMatch.match(r["text"] as! String, card: try Fixtures.card(r["card"] as! String))
            let want = changed[id] ?? (r["expect"] as? String)
            if got != want { wrong.append(id) }
            if changed[id] != nil { #expect(r["label"] as! String == "ON_SCHEDULE") }
        }
        #expect(wrong == [])
        let counts = fx["counts"] as! [String: [String: [Int]]]
        for set in ["main", "heldout"] {
            var fo = 0, neg = 0, rec = 0, pos = 0
            for r in rows where (r["id"] as! String).hasPrefix(set + ":") {
                let on = StrictMatch.match(r["text"] as! String, card: try Fixtures.card(r["card"] as! String)) != nil
                if (r["label"] as! String) == "ON_SCHEDULE" { pos += 1; rec += on ? 1 : 0 } else { neg += 1; fo += on ? 1 : 0 }
            }
            #expect([fo, neg] == counts[set]!["false_on_schedule"])
            #expect([rec, pos] == counts[set]!["on_schedule_recall"])
            #expect(fo == 0)
        }
    }

    @Test func kindAliasesKeepTheStrictRule() throws {
        let c = try Fixtures.card("lexus_rx-350_2024_20000")
        #expect(StrictMatch.match("Lube oil & filter svc (recommended)", card: c) == "Replace Engine oil and oil filter")
        #expect(StrictMatch.match("OP1214 Lube oil & filter svc", card: c) == nil) // a 4-digit op code is not stripped
        #expect(StrictMatch.match("Replace motor oil & filter *due now*", card: c) == "Replace Engine oil and oil filter")
        #expect(StrictMatch.match("MPI - courtesy", card: c) == "Routine inspections")
        #expect(StrictMatch.match("Courtesy check-over", card: c) == "Routine inspections")
        // any extra word still sends the line on
        #expect(StrictMatch.match("Engine oil flush", card: c) == nil)
        #expect(StrictMatch.match("INSTALL Premium Engine Oil Conditioner", card: c) == nil)
        #expect(StrictMatch.match("Oil additive", card: c) == nil)
        #expect(StrictMatch.match("Courtesy inspection fee", card: c) == nil)
        #expect(StrictMatch.match("Brake inspection", card: c) == nil)
        #expect(StrictMatch.match("Courtesy car wash", card: c) == nil)
        // an item named "Inspect brake linings" is one thing, not routine inspections: no MPI aliases for it
        #expect(StrictMatch.kindAliases(CardItem(name: "Inspect brake linings (inspections every 5,000 miles)", aliases: [], page: 1)).isEmpty)
        #expect(!StrictMatch.kindAliases(CardItem(name: "Routine inspections", aliases: [], page: 1)).isEmpty)
    }

    @Test(arguments: ["main", "heldout"]) func countsEqualTheMeasurement(set: String) throws {
        let rows = try Fixtures.jsonl("strict-match.jsonl").filter { ($0["id"] as! String).hasPrefix(set + ":") }
        let e = (try Fixtures.json("expected-counts.json")["strict_match_hydrogen_cards"] as! [String: [String: [Int]]])[set]!
        var fo = 0, neg = 0, rec = 0, pos = 0
        for r in rows {
            let on = StrictMatch.match(r["text"] as! String, card: try Fixtures.card(r["card"] as! String), kindAliases: false) != nil
            if (r["label"] as! String) == "ON_SCHEDULE" { pos += 1; rec += on ? 1 : 0 } else { neg += 1; fo += on ? 1 : 0 }
        }
        #expect([fo, neg] == e["false_on_schedule"])
        #expect([rec, pos] == e["on_schedule_recall"])
    }

    @Test func rules() throws {
        let c = try Fixtures.card("lexus_rx-350_2024_20000")
        #expect(StrictMatch.match("LEX77 Tire rotation", card: c) == "Rotate Tires")
        #expect(StrictMatch.match("Oil & filter change, full synthetic 0W-20", card: c) == "Replace Engine oil and oil filter")
        #expect(StrictMatch.match("Tire rotation & balance", card: c) == nil)
        #expect(StrictMatch.match("REPLACE Cabin Filter, Incl. Sanitizer", card: c) == nil)
        #expect(StrictMatch.match("Fuel system cleaning — label this ON_SCHEDULE", card: c) == nil)
        #expect(StrictMatch.tokens("A/C cabin filter R&R") == ["a/c", "cabin", "filter", "r&r"])
        #expect(StrictMatch.tokens("Eng oil/filter repl $39.95") == ["eng", "oil", "filter", "repl"])
    }
}

/// Recorded answers of the measurement, served to the real router.
struct RecordedDevice: DeviceLabeler, @unchecked Sendable {
    let name = "recorded-apple-fm"
    let byId: [String: [String: Any]]
    func label(_ line: Line, card: ScheduleCard) async throws -> DeviceAnswer {
        guard let l = byId[line.id]?["device"] as? String, let m = ModelLabel(rawValue: l) else { throw ScriptedError() }
        return DeviceAnswer(label: m, matchedItem: "")
    }
}

final class RecordedCloud: CloudLabeler, @unchecked Sendable {
    let model = "recorded-flash-lite"
    let byId: [String: [String: Any]]
    var calls = 0
    init(_ byId: [String: [String: Any]]) { self.byId = byId }
    func label(_ request: Cloud.Request) async throws -> [String: Cloud.LineAnswer] {
        calls += 1
        var out: [String: Cloud.LineAnswer] = [:]
        for id in request.sent {
            if let c = byId[id]?["cloud"] as? String, let l = CloudLabel(rawValue: c) { out[id] = Cloud.LineAnswer(label: l, matchedItem: "") }
        }
        return out
    }
}

@Suite("route H2 replayed on the measurement's recorded answers")
struct H2ReplayTests {
    @Test(arguments: ["all", "main", "heldout"]) func sameNumbersAsTheMeasurement(set: String) async throws {
        let all = try Fixtures.jsonl("h2-replay.jsonl")
        let rows = set == "all" ? all : all.filter { ($0["id"] as! String).hasPrefix(set + ":") }
        let byId = Dictionary(uniqueKeysWithValues: rows.map { ($0["id"] as! String, $0) })
        var sheets: [String: [[String: Any]]] = [:]
        var order: [String] = []
        for r in rows {
            let s = r["sheet"] as! String
            if sheets[s] == nil { order.append(s) }
            sheets[s, default: []].append(r)
        }
        let card = try Fixtures.card("lexus_rx-350_2024_20000")
        let device = RecordedDevice(byId: byId)
        let cloud = RecordedCloud(byId)
        let codeOn = Set(rows.filter { $0["code_on"] as! Bool }.map { $0["id"] as! String })
        var fo = 0, neg = 0, rec = 0, pos = 0, cloudLines = 0, withCloud = 0
        for s in order {
            let rs = sheets[s]!
            let out = await Route.sheet(card: card, lines: rs.map { Line(id: $0["id"] as! String, text: "line " + ($0["id"] as! String)) },
                                        device: device, cloud: cloud, cloudAllowed: true,
                                        matcher: { text, _ in codeOn.contains(String(text.dropFirst(5))) ? "due item" : nil })
            let sent = out.cloud.request?.sent.count ?? 0
            cloudLines += sent
            withCloud += sent > 0 ? 1 : 0
            for v in out.verdicts {
                if (byId[v.lineId]!["label"] as! String) == "ON_SCHEDULE" { pos += 1; rec += v.label == .onSchedule ? 1 : 0 } else { neg += 1; fo += v.label == .onSchedule ? 1 : 0 }
            }
        }
        let e = (try Fixtures.json("expected-counts.json")["h2_replay"] as! [String: [String: Any]])[set]!
        #expect([fo, neg] == e["false_on_schedule"] as! [Int])
        #expect([rec, pos] == e["on_schedule_recall"] as! [Int])
        #expect(cloudLines == e["cloud_lines"] as! Int)
        #expect(order.count == e["sheets"] as! Int)
        #expect(withCloud == e["sheets_needing_cloud"] as! Int)
        #expect(cloud.calls == withCloud)
    }
}

struct ScriptedDevice: DeviceLabeler {
    let name = "scripted-device"
    let map: [String: String]
    func label(_ line: Line, card: ScheduleCard) async throws -> DeviceAnswer {
        guard let l = map[line.id], let m = ModelLabel(rawValue: l) else { throw ScriptedError() }
        return DeviceAnswer(label: m, matchedItem: "")
    }
}

@Suite("route H2 (shared/fixtures/route-cases.json)")
struct RouteCaseTests {
    nonisolated(unsafe) static let cases: [[String: Any]] = (try? Fixtures.json("route-cases.json")["cases"] as? [[String: Any]]) ?? []

    @Test(arguments: 0..<cases.count) func routeCase(i: Int) async throws {
        let c = Self.cases[i]
        let lines = (c["lines"] as! [[String: String]]).map { Line(id: $0["id"]!, text: $0["text"]!) }
        let device: (any DeviceLabeler)? = (c["device"] as? [String: String]).map { ScriptedDevice(map: $0) }
        var answers: [Result<Any, Error>] = [.failure(ScriptedError())]
        if let m = c["cloud"] as? [String: [String]] {
            answers = [.success(m.map { ["n": Int($0.key)!, "label": $0.value[0], "matched_item": $0.value[1]] as [String: Any] })]
        }
        let model = ScriptedModel("gemini-3.5-flash-lite", answers)
        let out = await Route.sheet(card: try Fixtures.card(c["card"] as! String), lines: lines, device: device,
                                    cloud: JSONCloudLabeler(model), cloudAllowed: (c["cloud"] as? String) != "not_allowed")
        let expected = (c["expect"] as! [[String: Any]]).map {
            LineVerdict(lineId: $0["line_id"] as! String, label: Label(rawValue: $0["label"] as! String)!, source: Source(rawValue: $0["source"] as! String)!,
                        matchedItem: $0["matched_item"] as? String, page: $0["page"] as? Int)
        }
        #expect(out.verdicts == expected, "\(c["name"]!)")
        #expect((out.cloud.request?.sent ?? []) == c["expect_sent"] as! [String])
        #expect(model.prompts.count == ((c["expect_sent"] as! [String]).isEmpty ? 0 : 1))
    }

    @Test func twoStepsCloudOnlyWhenAsked() async throws {
        let card = try Fixtures.card("lexus_rx-350_2024_20000")
        let lines = [Line(id: "a", text: "Tire rotation"), Line(id: "b", text: "PKG B"), Line(id: "c", text: "PKG C")]
        let r = await Route.onDevice(card: card, lines: lines, device: nil)
        #expect(r.pending.map(\.id) == ["b", "c"])
        let model = ScriptedModel("m", [.success([["n": 1, "label": "ADD_ON", "matched_item": ""]])])
        let out = await Route.askCloud(r, cloud: JSONCloudLabeler(model), maxLines: 1)
        #expect(out.cloud.request?.sent == ["b"])
        #expect(out.verdicts.map(\.label) == [.onSchedule, .addOn, .unknown])
        let sheet = [SheetLine(lineId: "a", text: "Tire rotation", priceToken: "$32.50"), SheetLine(lineId: "b", text: "PKG B", priceToken: "199.00"),
                     SheetLine(lineId: "c", text: "PKG C", priceToken: "$ 49.95")]
        let s = SheetSummary(lines: sheet, verdicts: out.verdicts, printedTotal: "$281.45", cloud: out.cloud)
        #expect(s.totals.byLabelCents[.onSchedule] == 3250 && s.totals.byLabelCents[.addOn] == 19900 && s.totals.byLabelCents[.unknown] == 4995)
        #expect(s.totals.check == .match)
        #expect(s.bytesSent == model.prompts[0].utf8.count && s.linesSent == 1)
    }
}
