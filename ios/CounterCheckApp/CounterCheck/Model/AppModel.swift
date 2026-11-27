import CCCore
import Foundation
import Observation
import os
import UIKit

/// One line of the app log: counts, statuses and timings only — never sheet text, prices, names or VINs.
/// Goes to stdout and to the unified log (`log stream --predicate 'subsystem == "com.retailbox.countercheck"'`).
enum AppLog {
    static let logger = Logger(subsystem: "com.retailbox.countercheck", category: "cc")

    static func line(_ tag: String, _ fields: [String: String]) {
        let body = fields.keys.sorted().map { "\($0)=\(fields[$0]!)" }.joined(separator: " ")
        print("\(tag) \(body)")
        fflush(stdout)
        logger.notice("\(tag, privacy: .public) \(body, privacy: .public)")
    }
}

@MainActor
@Observable
final class AppModel {
    enum Stage: Equatable { case vehicle, reading, result }

    var stage: Stage = .vehicle
    var vehicle: Vehicle = Vehicle.catalog[0]
    var cardLoad: CardLoad = .idle
    var sheetImage: UIImage?
    var sheetName = ""
    var lines: [SheetLine] = []
    var charges: [SheetLine] = []
    var printedTotal: String?
    var route: Route.OnDevice?
    var verdicts: [LineVerdict] = []
    var cloudStep: Route.CloudStep?
    var screen: SheetScreen?
    var bytesSent = 0
    var cloudCalls = 0
    var readStep = 0
    var checkedLines = 0
    var linesToCheck = 0
    var cloudBusy = false
    var error: String?
    var showCloudSheet = false
    var showQuestions = false

    var engine: any CheckEngine
    var firebaseConfigured: Bool
    var firestoreCheck = false
    var debugTotals = false

    init(engine: any CheckEngine, firebaseConfigured: Bool) {
        self.engine = engine
        self.firebaseConfigured = firebaseConfigured
    }

    var card: StoredCard? {
        if case .ready(let c, _) = cardLoad { return c }
        return nil
    }

    var cardOrigin: CardOrigin? {
        if case .ready(_, let o) = cardLoad { return o }
        return nil
    }

    func loadCard() async {
        cardLoad = .loading
        let (load, detail) = await CardSource(firebase: firebaseConfigured).load(vehicle)
        cardLoad = load
        var f = ["key": vehicle.key, "detail": detail ?? "-"]
        switch load {
        case .ready(let c, let o): f["result"] = "ready"; f["origin"] = "\(o)"; f["verified"] = "\(c.verified)"; f["items"] = "\(c.card.items.count)"
        case .missing: f["result"] = "missing"
        case .failed: f["result"] = "failed"
        default: break
        }
        AppLog.line("CC-CARD", f)
        if firestoreCheck && firebaseConfigured {
            let without = await CCFirebaseProbe.readWithoutAppCheck(vehicle.key)
            AppLog.line("CC-FIRESTORE", ["without_app_check": without])
        }
    }

    /// Photo → lines (Vision + code) → route on the phone.
    func check(image: UIImage, name: String) async {
        guard let card else { error = "No schedule card for this vehicle yet."; return }
        sheetImage = image
        sheetName = name
        stage = .reading
        readStep = 1
        error = nil
        cloudStep = nil
        bytesSent = 0
        do {
            let r = try await SheetReader.read(image)
            lines = r.lines
            charges = r.charges
            printedTotal = r.printedTotal
            AppLog.line("CC-OCR", ["observations": "\(r.observations)", "lines": "\(r.lines.count)", "ms": "\(r.ms)",
                                   "charges": "\(r.charges.count)", "dropped": "\(r.dropped)",
                                   "printed_total": r.printedTotal == nil ? "absent" : "read"])
        } catch {
            self.error = "Could not read text on this photo. Try a sharper, straight photo of the sheet."
            AppLog.line("CC-OCR", ["error": "\(error)"])
            stage = .vehicle
            return
        }
        readStep = 2
        let routeLines = lines.map(Line.init)
        linesToCheck = Privacy.splitHeader(routeLines).service.count
        checkedLines = 0
        readStep = 3
        let t0 = Date()
        let r = await engine.onDevice(card: card.card, lines: routeLines, progress: { n in
            Task { @MainActor [weak self] in self?.checkedLines = max(self?.checkedLines ?? 0, n) }
        }, log: { e in
            AppLog.line("CC-ROUTE", ["event": e.event] .merging(e.counts.mapValues { "\($0)" }) { a, _ in a })
        })
        AppLog.line("CC-DEVICE", ["ms": "\(Int(Date().timeIntervalSince(t0) * 1000))", "device": engine.deviceName])
        route = r
        verdicts = r.verdicts + chargeVerdicts
        rebuild()
        readStep = 4
        stage = .result
    }

    /// Charges printed on the sheet go to the fees group by code: no model, never sent anywhere.
    var chargeVerdicts: [LineVerdict] { charges.map { LineVerdict(lineId: $0.lineId, label: .repairOrFee, source: .code) } }

    func rebuild() {
        guard let card else { return }
        screen = SheetScreen(lines: lines + charges, verdicts: verdicts, card: card.card, printedTotal: printedTotal,
                             chargeIds: Set(charges.map(\.lineId)))
        if let s = screen, debugTotals {
            AppLog.line("CC-TOTAL", ["printed_token": printedTotal ?? "-", "printed_cents": s.totals.printedCents.map { "\($0)" } ?? "-",
                                     "lines_cents": "\(s.totals.menuCents)", "diff_cents": s.totals.diffCents.map { "\($0)" } ?? "-",
                                     "check": s.totals.check.rawValue])
        }
        if let s = screen {
            AppLog.line("CC-SCREEN", Dictionary(uniqueKeysWithValues: SheetScreen.order.map { l in
                (l.rawValue.lowercased(), "\(s.groups.first { $0.label == l }?.rows.count ?? 0)")
            }).merging(["total_check": s.totals.check.rawValue, "bytes_sent": "\(bytesSent)"]) { a, _ in a })
        }
    }

    var cloudPreview: Cloud.Request? {
        guard let route else { return nil }
        return engine.cloudPreview(route)
    }

    var pendingCount: Int { route?.pending.count ?? 0 }

    func askCloud() async {
        guard let route, !cloudBusy else { return }
        let preview = engine.cloudPreview(route)
        cloudBusy = true
        defer { cloudBusy = false }
        let r = await engine.askCloud(route, log: { e in
            AppLog.line("CC-CLOUD", ["event": e.event, "ok": e.ok.map { "\($0)" } ?? "-", "model": e.model ?? "-"]
                .merging(e.counts.mapValues { "\($0)" }) { a, _ in a })
        })
        cloudStep = r.cloud
        if r.cloud.called {
            cloudCalls += 1
            bytesSent += r.cloud.request?.bytesTotal ?? 0
        }
        AppLog.line("CC-CLOUD-PREVIEW", ["same_as_sent": "\(preview == r.cloud.request)", "called": "\(r.cloud.called)",
                                         "error": r.cloud.error ?? "-"])
        if let e = r.cloud.error, r.cloud.called {
            error = "The cloud did not answer (\(e)). The lines stay unknown; you can try again."
        }
        verdicts = r.verdicts + chargeVerdicts
        // lines the cloud has answered are no longer pending
        let answered = Set(r.verdicts.filter { $0.source == .cloud }.map(\.lineId))
        self.route?.verdicts = r.verdicts
        self.route?.pending.removeAll { answered.contains($0.id) }
        rebuild()
    }

    func startOver() {
        stage = .vehicle
        lines = []
        charges = []
        route = nil
        verdicts = []
        screen = nil
        cloudStep = nil
        bytesSent = 0
        error = nil
        showCloudSheet = false
        showQuestions = false
    }
}
