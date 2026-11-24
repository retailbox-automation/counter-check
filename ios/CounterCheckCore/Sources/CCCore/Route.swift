import Foundation

/// The on-device answer for one line.
public struct DeviceAnswer: Sendable, Equatable {
    public var label: ModelLabel
    public var matchedItem: String

    public init(label: ModelLabel, matchedItem: String) {
        self.label = label
        self.matchedItem = matchedItem
    }
}

/// The on-device step: Apple Foundation Models through Firebase AI Logic (CCFirebase). Whatever it says,
/// ON_SCHEDULE from the device never decides a line by itself (route H2).
public protocol DeviceLabeler: Sendable {
    var name: String { get }
    func label(_ line: Line, card: ScheduleCard) async throws -> DeviceAnswer
}

/// Log events carry counts and flags only — never line text, names or numbers from the sheet.
public struct LogEvent: Sendable, Equatable {
    public var event: String
    public var counts: [String: Int]
    public var ok: Bool?
    public var model: String?
}

public typealias Logger = @Sendable (LogEvent) -> Void

/// Route H2 of the core measurement in two steps, same as web/core/src/route.ts:
///  1. on the phone — the strict card match says ON_SCHEDULE; else the on-device model keeps ADD_ON and REPAIR_OR_FEE;
///     its ON_SCHEDULE without the strict match, UNKNOWN, UNCLEAR and failures wait for the cloud;
///  2. the cloud, when the user asks ("Ask the cloud"): one call for all waiting lines, its answer is final for them
///     (UNCLEAR -> UNKNOWN). Not asked, offline or failing: UNKNOWN with source none.
public enum Route {
    public struct OnDevice: Sendable {
        public var card: ScheduleCard
        public var verdicts: [LineVerdict]
        public var pending: [Line]
        public var header: [String]
    }

    public struct CloudStep: Sendable {
        public var called: Bool
        public var request: Cloud.Request?
        public var error: String?
        public var ms: Int?

        public init(called: Bool, request: Cloud.Request? = nil, error: String? = nil, ms: Int? = nil) {
            self.called = called
            self.request = request
            self.error = error
            self.ms = ms
        }
    }

    public typealias Matcher = @Sendable (String, ScheduleCard) -> String?

    static func verdict(_ card: ScheduleCard, _ id: String, _ label: Label, _ source: Source, _ matched: String? = nil) -> LineVerdict {
        var v = LineVerdict(lineId: id, label: label, source: source)
        if let matched, !matched.isEmpty {
            v.matchedItem = matched
            if let p = StrictMatch.findItem(card.items, name: matched)?.page { v.page = p }
        }
        return v
    }

    public static func onDevice(card: ScheduleCard, lines: [Line], device: (any DeviceLabeler)?, matcher: Matcher? = nil, log: Logger? = nil) async -> OnDevice {
        let match = matcher ?? { StrictMatch.match($0, card: $1) }
        let (service, header) = Privacy.splitHeader(lines)
        var verdicts: [LineVerdict] = []
        var pending: [Line] = []
        var code = 0, onDevice = 0, deviceErrors = 0
        for l in service {
            if let m = match(l.text, card) {
                verdicts.append(verdict(card, l.id, .onSchedule, .code, m))
                code += 1
                continue
            }
            if let device {
                do {
                    let a = try await device.label(l, card: card)
                    if a.label == .addOn || a.label == .repairOrFee {
                        verdicts.append(verdict(card, l.id, a.label == .addOn ? .addOn : .repairOrFee, .device, a.matchedItem))
                        onDevice += 1
                        continue
                    }
                } catch {
                    deviceErrors += 1
                }
            }
            verdicts.append(LineVerdict(lineId: l.id, label: .unknown, source: .none))
            pending.append(l)
        }
        log?(LogEvent(event: "device_route", counts: ["lines": service.count, "header": header.count, "code": code, "device": onDevice,
                                                      "pending": pending.count, "device_errors": deviceErrors]))
        return OnDevice(card: card, verdicts: verdicts, pending: pending, header: header.map(\.id))
    }

    /// Sends the waiting lines (at most `maxLines`, Remote Config cloud_max_lines) in one call.
    public static func askCloud(_ route: OnDevice, cloud: any CloudLabeler, maxLines: Int? = nil, log: Logger? = nil) async -> (verdicts: [LineVerdict], cloud: CloudStep) {
        if route.pending.isEmpty { return (route.verdicts, CloudStep(called: false)) }
        let lines = Array(route.pending.prefix(max(0, maxLines ?? route.pending.count)))
        let request: Cloud.Request
        do {
            request = try Cloud.buildRequest(card: route.card, lines: lines)
        } catch {
            return (route.verdicts, CloudStep(called: false, error: "refused: \(error)"))
        }
        if request.sent.isEmpty { return (route.verdicts, CloudStep(called: false, request: request)) }
        let t0 = Date()
        let answers: [String: Cloud.LineAnswer]
        do {
            answers = try await cloud.label(request)
        } catch {
            let ms = Int(Date().timeIntervalSince(t0) * 1000)
            log?(LogEvent(event: "cloud_call", counts: ["sent": request.sent.count, "bytes": request.bytesTotal, "ms": ms], ok: false, model: cloud.model))
            return (route.verdicts, CloudStep(called: true, request: request, error: String(describing: type(of: error)), ms: ms))
        }
        let ms = Int(Date().timeIntervalSince(t0) * 1000)
        let verdicts = route.verdicts.map { v -> LineVerdict in
            guard v.source == .none, let a = answers[v.lineId] else { return v }
            switch a.label {
            case .unclear: return verdict(route.card, v.lineId, .unknown, .cloud)
            case .onSchedule: return verdict(route.card, v.lineId, .onSchedule, .cloud, a.matchedItem)
            case .addOn: return verdict(route.card, v.lineId, .addOn, .cloud, a.matchedItem)
            case .repairOrFee: return verdict(route.card, v.lineId, .repairOrFee, .cloud, a.matchedItem)
            }
        }
        log?(LogEvent(event: "cloud_call", counts: ["sent": request.sent.count, "answered": answers.count, "bytes": request.bytesTotal, "ms": ms], ok: true, model: cloud.model))
        return (verdicts, CloudStep(called: true, request: request, ms: ms))
    }

    /// Both steps at once (tests, batch runs). `cloudAllowed` = the user asked and the cloud switch is on.
    public static func sheet(card: ScheduleCard, lines: [Line], device: (any DeviceLabeler)?, cloud: (any CloudLabeler)?, cloudAllowed: Bool,
                             maxCloudLines: Int? = nil, matcher: Matcher? = nil, log: Logger? = nil) async -> (verdicts: [LineVerdict], cloud: CloudStep, header: [String]) {
        let r = await onDevice(card: card, lines: lines, device: device, matcher: matcher, log: log)
        guard let cloud, cloudAllowed else { return (r.verdicts, CloudStep(called: false), r.header) }
        let c = await askCloud(r, cloud: cloud, maxLines: maxCloudLines, log: log)
        return (c.verdicts, c.cloud, r.header)
    }
}
