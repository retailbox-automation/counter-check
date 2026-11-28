import CCCore
import Foundation
import Testing
@testable import CounterCheck

private func card() throws -> ScheduleCard {
    let url = try #require(Bundle.main.url(forResource: "card-lexus_rx-350_2024_20000", withExtension: "json"))
    return try ScheduleCard.decode(Data(contentsOf: url))
}

private func line(_ id: String, _ text: String, _ price: String) -> SheetLine { SheetLine(lineId: id, text: text, priceToken: price) }

@Suite struct SheetScreenTests {
    @Test func groupsSumsAndTowerComeFromPrices() throws {
        let c = try card()
        let lines = [line("l00", "OIL & FILTER CHANGE", "$89.95"), line("l01", "Tire rotation", "$39.95"),
                     line("l02", "Fuel injector service", "$149.95"), line("l03", "Front brake pads", "$289.50"),
                     line("l04", "Climate system refresh", "$99.95"), line("l05", "VIN 2T2BAMBA8RC000000", "")]
        let verdicts = [LineVerdict(lineId: "l00", label: .onSchedule, source: .code, matchedItem: "Replace Engine oil and oil filter", page: 50),
                        LineVerdict(lineId: "l01", label: .onSchedule, source: .code, matchedItem: "Rotate Tires", page: 50),
                        LineVerdict(lineId: "l02", label: .addOn, source: .device),
                        LineVerdict(lineId: "l03", label: .repairOrFee, source: .device),
                        LineVerdict(lineId: "l04", label: .unknown, source: .none)]
        let s = SheetScreen(lines: lines, verdicts: verdicts, card: c, printedTotal: "$669.30")
        #expect(s.groups.map(\.label) == [.onSchedule, .addOn, .repairOrFee, .unknown])
        #expect(s.groups.map(\.cents) == [12990, 14995, 28950, 9995])
        #expect(s.totalCents == 66930)
        #expect(s.lineCount == 5) // the header line has no verdict and is not shown
        #expect(s.totals.check == .match)
        #expect(s.unknownCount == 1)
        // tower: one block per priced line, shares add up to 1, the biggest price is the tallest block
        #expect(s.blocks.count == 5)
        #expect(abs(s.blocks.reduce(0) { $0 + $1.share } - 1) < 1e-9)
        #expect(s.blocks.max { $0.share < $1.share }?.id == "l03")
        #expect(abs(s.blocks.first { $0.id == "l01" }!.share - 3995.0 / 66930.0) < 1e-9)
    }

    @Test func addOnWithDueItemInsideSaysSo() throws {
        let c = try card()
        let lines = [line("l00", "REPLACE Cabin Filter, Incl. Sanitizer", "$119.95")]
        let v = [LineVerdict(lineId: "l00", label: .addOn, source: .device, matchedItem: "Replace Cabin air filter")]
        let s = SheetScreen(lines: lines, verdicts: v, card: c, printedTotal: nil)
        let r = try #require(s.groups.first?.rows.first)
        #expect(r.page == 50)
        #expect(r.note == "Replace Cabin air filter inside is on the schedule · schedule p. 50")
        let q = s.advisorQuestions(mileage: 20000)
        #expect(q == ["“REPLACE Cabin Filter, Incl. Sanitizer”: can you do only “Replace Cabin air filter” (it is on the factory schedule) without the extra?"])
    }

    @Test func matchedItemThatIsNotDueIsNotCalledScheduled() throws {
        let c = try card()
        // the on-device model may name an item listed as NOT DUE at this mileage; it must not be shown as scheduled
        let lines = [line("l00", "Coolant exchange", "$197.50"), line("l01", "Fuel system additive", "$43.00")]
        let v = [LineVerdict(lineId: "l00", label: .addOn, source: .device, matchedItem: "Coolant exchange"),
                 LineVerdict(lineId: "l01", label: .addOn, source: .device, matchedItem: "Fuel system cleaner")]
        let s = SheetScreen(lines: lines, verdicts: v, card: c, printedTotal: nil)
        let rows = try #require(s.groups.first?.rows)
        #expect(rows[0].dueItem == nil)
        #expect(rows[0].note == "Schedule: Replace Engine coolant/intercooler coolant is due at 100,000 miles · p. 60")
        #expect(rows[1].note == nil)
        let q = s.advisorQuestions(mileage: 20000)
        #expect(q[0] == "“Coolant exchange”: the factory schedule lists “Replace Engine coolant/intercooler coolant” at 100,000 miles, not 20,000. Why do you recommend it now?")
        #expect(q[1].contains("is not on the factory schedule at 20,000 miles"))
        #expect(!q.joined().contains("can you do only"))
    }

    @Test func suspectedShiftWarnsAndIsNotFilledFromTheTotal() throws {
        let c = try card()
        // the first price was lost and the others slid up one line: the last line has no price
        let lines = [line("l00", "Rotate tires", "$105.00"), line("l01", "Brake inspection w/ clean", "$139.00"),
                     line("l02", "Brake fluid flush", "$88.00"), line("l03", "Engine restoration", "")]
        let v = lines.map { LineVerdict(lineId: $0.lineId, label: .addOn, source: .device) }
        let s = SheetScreen(lines: lines, verdicts: v, card: c, printedTotal: "$364.50")
        #expect(s.shiftSuspected)
        #expect(s.groups.first?.rows.last?.cents == nil)   // not filled with $32.50 from the total
        #expect(s.totalCents == 33200)
    }

    @Test func sheetWithoutLinePricesSaysSoAndAsksForPrices() throws {
        let c = try card()
        let lines = [line("l00", "REPLACE Engine Oil and Oil Filter", ""), line("l01", "INSTALL Premium Engine Oil Conditioner", ""),
                     line("l02", "PERFORM Wheel Alignment", ""), line("c00", "Shop Charges:", "$ 78.29"), line("c01", "Tax:", "$ 48.77")]
        let v = [LineVerdict(lineId: "l00", label: .onSchedule, source: .code, matchedItem: "Replace Engine oil and oil filter"),
                 LineVerdict(lineId: "l01", label: .addOn, source: .device),
                 LineVerdict(lineId: "l02", label: .repairOrFee, source: .device),
                 LineVerdict(lineId: "c00", label: .repairOrFee, source: .code), LineVerdict(lineId: "c01", label: .repairOrFee, source: .code)]
        let s = SheetScreen(lines: lines, verdicts: v, card: c, printedTotal: "$ 801.05", chargeIds: ["c00", "c01"])
        #expect(s.unpricedSheet)
        #expect(s.lineCount == 3)   // charges are not counted as service lines
        #expect(!s.shiftSuspected)
        #expect(s.printedTotalCents == 80105)
        let fees = try #require(s.groups.first { $0.label == .repairOrFee })
        #expect(fees.rows.filter(\.isCharge).map(\.text) == ["Shop Charges:", "Tax:"])
        #expect(fees.rows.first { $0.isCharge }?.note == "Printed on the sheet under the services")
        let q = s.advisorQuestions(mileage: 20000)
        #expect(q.first == "The sheet has no price for each line. Can you price each line before I decide?")
        #expect(!q.contains { $0.contains("Shop Charges") || $0.contains("Tax:") })   // no repair question about a tax
        #expect(q.contains { $0.contains("PERFORM Wheel Alignment") })
    }

    @Test func groupCountsWithoutChargesAreUnchanged() throws {
        let c = try card()
        let lines = [line("l00", "Tire rotation", "$39.95"), line("l01", "Engine air treatment", "$89.95"),
                     line("l02", "Fuel injector service", "$149.95")]
        let v = [LineVerdict(lineId: "l00", label: .onSchedule, source: .code, matchedItem: "Rotate Tires"),
                 LineVerdict(lineId: "l01", label: .addOn, source: .device), LineVerdict(lineId: "l02", label: .addOn, source: .device)]
        let s = SheetScreen(lines: lines, verdicts: v, card: c, printedTotal: nil)
        #expect(s.groups.map { $0.countText() } == ["1 line", "2 lines"])
        #expect(s.groups.map { $0.countText(short: true) } == ["1 line", "2 lines"])
        #expect(s.groups.allSatisfy { $0.chargeCount == 0 })
    }

    @Test func groupWithAPrintedChargeCountsItApart() throws {
        let c = try card()
        // like the RAV4 sample sheet: 11 service lines, SHOP SUPPLIES printed under them, in Repair or fee
        var lines = (0..<11).map { line(String(format: "l%02d", $0), "Service \($0)", "$10.00") }
        lines.append(line("c00", "SHOP SUPPLIES", "$18.88"))
        var v = (0..<2).map { LineVerdict(lineId: String(format: "l%02d", $0), label: .onSchedule, source: .code) }
        v += (2..<6).map { LineVerdict(lineId: String(format: "l%02d", $0), label: .addOn, source: .device) }
        v += (6..<11).map { LineVerdict(lineId: String(format: "l%02d", $0), label: .repairOrFee, source: .device) }
        v.append(LineVerdict(lineId: "c00", label: .repairOrFee, source: .code))
        let s = SheetScreen(lines: lines, verdicts: v, card: c, printedTotal: nil, chargeIds: ["c00"])
        #expect(s.lineCount == 11)
        #expect(s.groups.map { $0.countText() } == ["2 lines", "4 lines", "5 lines + 1 charge"])
        #expect(s.groups.map { $0.countText(short: true) } == ["2 lines", "4 lines", "5 + 1 fee"])
        #expect(s.groups.reduce(0) { $0 + $1.serviceCount } == s.lineCount)   // the group counts add up to the header
        // a group of charges only, and plurals
        let only = SheetScreen(lines: [line("c00", "Shop Charges:", "$78.29"), line("c01", "Tax:", "$48.77")],
                               verdicts: [LineVerdict(lineId: "c00", label: .repairOrFee, source: .code),
                                          LineVerdict(lineId: "c01", label: .repairOrFee, source: .code)],
                               card: c, printedTotal: nil, chargeIds: ["c00", "c01"])
        #expect(only.groups.first?.countText() == "2 charges")
        #expect(only.groups.first?.countText(short: true) == "2 fees")
    }

    @Test func questionsSkipScheduledLinesAndFlagMismatch() throws {
        let c = try card()
        let lines = [line("l00", "Tire rotation", "$39.95"), line("l01", "Engine air treatment", "$89.95"),
                     line("l02", "Throttle body service", "$169.95")]
        let v = [LineVerdict(lineId: "l00", label: .onSchedule, source: .code, matchedItem: "Rotate Tires"),
                 LineVerdict(lineId: "l01", label: .addOn, source: .cloud),
                 LineVerdict(lineId: "l02", label: .unknown, source: .cloud)]
        let s = SheetScreen(lines: lines, verdicts: v, card: c, printedTotal: "$399.85")
        #expect(s.totals.check == .mismatch)
        let q = s.advisorQuestions(mileage: 20000)
        #expect(q.count == 3)
        #expect(q[0].contains("not on the factory schedule at 20,000 miles"))
        #expect(q[1].contains("what exactly is this"))
        #expect(q[2].contains("do not add up"))
        #expect(s.groups.first { $0.label == .unknown }?.rows.first?.note == "The cloud could not tell either")
    }

    @Test func unreadablePriceIsFlaggedAndNotSummed() throws {
        let c = try card()
        let lines = [line("l00", "Tire rotation", "$39.95"), line("l01", "Wheel alignment", "12?.9")]
        let v = [LineVerdict(lineId: "l00", label: .onSchedule, source: .code, matchedItem: "Rotate Tires"),
                 LineVerdict(lineId: "l01", label: .repairOrFee, source: .device)]
        let s = SheetScreen(lines: lines, verdicts: v, card: c, printedTotal: nil)
        let r = try #require(s.groups.last?.rows.first)
        #expect(r.priceNeedsCheck)
        #expect(s.blocks.count == 1)
    }
}
