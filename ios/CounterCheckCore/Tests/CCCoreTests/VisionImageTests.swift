#if canImport(Vision) && os(macOS)
import AppKit
import Foundation
import Testing
import Vision
@testable import CCCore

/// End to end on a real Apple Vision read (macOS host, same settings as the app): a synthetic sheet that prints no price
/// on each line, a header with a made-up customer and the example VIN, bullets, a menu total, charges and a total.
@Suite struct VisionImageTests {
    func observations(_ file: String) throws -> [Rows.Observation] {
        let url = Fixtures.root.appendingPathComponent("images/\(file)")
        let img = try #require(NSImage(contentsOf: url)?.cgImage(forProposedRect: nil, context: nil, hints: nil))
        let req = VNRecognizeTextRequest()
        req.recognitionLevel = .accurate
        req.usesLanguageCorrection = false
        try VNImageRequestHandler(cgImage: img, options: [:]).perform([req])
        return (req.results ?? []).compactMap { o in
            o.topCandidates(1).first.map { Rows.Observation(text: $0.string, x: Double(o.boundingBox.minX), y: Double(o.boundingBox.minY), conf: Double($0.confidence)) }
        }
    }

    @Test func unpricedSheetEndToEnd() throws {
        let ordered = Rows.measurementOrder(try observations("sample-unpriced-sheet.jpg"))
        let total = Rows.printedTotalLine(ordered)
        // the services end at the TOTAL line; its amount is checked only when read exactly (Vision versions differ:
        // one read "$ 801.05", another "$ 801.0û")
        let totalCents: Int? = total?.token.flatMap { Price.parse($0).cents }
        #expect(totalCents == 80105 || (total != nil && totalCents == nil), "\(String(describing: total))")
        let lay = Rows.layout(Rows.dropBelowTotal(Rows.rows(ordered), total: total))
        let service = Rows.sheetLines(lay.service)
        #expect(service.count == 8, "\(service.map(\.text))")
        #expect(service.first?.text.hasPrefix("REPLACE Engine Oil") == true)
        #expect(Rows.unpricedSheet(service))
        #expect(lay.charges.count == 3, "\(lay.charges.map(\.text))")
        let chargeCents: [Int] = Rows.chargeLines(lay.charges).compactMap(\.priceCents)
        let chargeSum: Int = chargeCents.reduce(0, +)
        #expect(chargeSum == 12905)
        // the header (customer, VIN, advisor, model…) is not a service line; nothing personal reaches the route
        let all = service.map(\.text).joined(separator: " | ")
        for personal in ["SAMPLE", "1HGCM82633A004352", "Example"] {
            #expect(!all.contains(personal), "\(all)")
        }
        #expect(lay.dropped >= 4)
    }
}
#endif
