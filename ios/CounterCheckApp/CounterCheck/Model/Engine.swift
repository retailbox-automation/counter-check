import CCCore
import CCDevice
import CCFirebase
import Foundation

/// The two steps of route H2 behind one interface: with Firebase (Apple Foundation Models through Firebase AI Logic on
/// the device, Gemini through Firebase AI Logic in the cloud) or, without a Firebase config, the device only.
protocol CheckEngine: Sendable {
    var deviceName: String { get }
    /// nil: this build has no cloud step.
    var cloudModel: String? { get }
    var cloudMaxLines: Int { get }
    func onDevice(card: ScheduleCard, lines: [Line], progress: @escaping @Sendable (Int) -> Void, log: Logger?) async -> Route.OnDevice
    func askCloud(_ route: Route.OnDevice, log: Logger?) async -> (verdicts: [LineVerdict], cloud: Route.CloudStep)
}

extension CheckEngine {
    /// Exactly what "Ask the cloud" would send for this sheet (same lines and the same request builder as the call).
    func cloudPreview(_ route: Route.OnDevice) -> Cloud.Request? {
        guard cloudModel != nil, !route.pending.isEmpty else { return nil }
        let lines = Array(route.pending.prefix(max(0, cloudMaxLines)))
        return try? Cloud.buildRequest(card: route.card, lines: lines)
    }
}

/// Counts the lines the device step has looked at (for the progress on the reading screen).
struct CountingLabeler: DeviceLabeler {
    let inner: any DeviceLabeler
    let progress: @Sendable (Int) -> Void
    let counter = Counter()
    var name: String { inner.name }

    final class Counter: @unchecked Sendable {
        private let lock = NSLock()
        private var n = 0
        func next() -> Int { lock.lock(); defer { lock.unlock() }; n += 1; return n }
    }

    func label(_ line: Line, card: ScheduleCard) async throws -> DeviceAnswer {
        defer { progress(counter.next()) }
        return try await inner.label(line, card: card)
    }
}

struct FirebaseEngine: CheckEngine {
    let ai: CounterCheckAI
    var deviceName: String { "Apple Foundation Models via Firebase AI Logic" }
    var cloudModel: String? { ai.config.cloudEnabled ? ai.config.cloudModel : nil }
    var cloudMaxLines: Int { ai.config.cloudMaxLines }

    init(config: CCConfig) { ai = CounterCheckAI(config: config) }

    func onDevice(card: ScheduleCard, lines: [Line], progress: @escaping @Sendable (Int) -> Void, log: Logger?) async -> Route.OnDevice {
        await Route.onDevice(card: card, lines: lines, device: CountingLabeler(inner: ai.device, progress: progress), log: log)
    }

    func askCloud(_ route: Route.OnDevice, log: Logger?) async -> (verdicts: [LineVerdict], cloud: Route.CloudStep) {
        await ai.askCloud(route, log: log)
    }
}

/// No Firebase config in the build: the strict code and Apple Foundation Models (FoundationModels directly), no cloud.
struct DeviceOnlyEngine: CheckEngine {
    var deviceName: String { "Apple Foundation Models (no Firebase config in this build)" }
    var cloudModel: String? { nil }
    var cloudMaxLines: Int { 0 }

    func onDevice(card: ScheduleCard, lines: [Line], progress: @escaping @Sendable (Int) -> Void, log: Logger?) async -> Route.OnDevice {
        let device: (any DeviceLabeler)? = SystemModelAsk.available
            ? CountingLabeler(inner: SessionDeviceLabeler(name: "apple-foundation-models", ask: SystemModelAsk.ask), progress: progress)
            : nil
        return await Route.onDevice(card: card, lines: lines, device: device, log: log)
    }

    func askCloud(_ route: Route.OnDevice, log: Logger?) async -> (verdicts: [LineVerdict], cloud: Route.CloudStep) {
        (route.verdicts, Route.CloudStep(called: false, error: "no Firebase config in this build"))
    }
}
