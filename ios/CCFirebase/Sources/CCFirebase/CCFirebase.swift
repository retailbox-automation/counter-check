import CCCore
import CCDevice
import FirebaseAILogic
import FirebaseAppCheck
import FirebaseCore
import FirebaseRemoteConfig
import Foundation
import FoundationModels

/// Apple's on-device model as reported in `modelVersion` by Firebase AI Logic.
let appleOnDeviceModelVersion = "apple-foundation-models-system-language-model"

public enum CCFirebaseError: Error, Equatable {
    case emptyAnswer
    /// The on-device step was answered by something other than the on-device model.
    case notOnDevice(String)
}

/// The cloud step through Firebase AI Logic: Gemini (Remote Config `cloud_model`), the measured JSON response
/// schema, temperature 0. Only the cloud request built by `Cloud.buildRequest` is sent — no header lines, no VIN.
public struct FirebaseCloudModel: JSONModel {
    public let name: String
    let ai: FirebaseAI

    public init(ai: FirebaseAI, name: String) {
        self.ai = ai
        self.name = name
    }

    public static let responseSchema = Schema.array(items: .object(properties: [
        "n": .integer(),
        "label": .enumeration(values: CloudLabel.allCases.map(\.rawValue)),
        "matched_item": .string(),
    ]))

    public func generateJSON(prompt: String) async throws -> (json: Data, inCloud: Bool) {
        let model = ai.generativeModel(
            modelName: name,
            generationConfig: GenerationConfig(temperature: 0, responseMIMEType: "application/json", responseSchema: Self.responseSchema))
        let r = try await model.generateContent(prompt)
        guard let text = r.text else { throw CCFirebaseError.emptyAnswer }
        return (Data(text.utf8), true)
    }
}

public enum FirebaseDevice {
    /// The on-device step through Firebase AI Logic: Apple Foundation Models (`.systemModel()`), never the cloud.
    /// An answer that did not come from the on-device model is refused, so the line waits for "Ask the cloud".
    public static func labeler(ai: FirebaseAI) -> SessionDeviceLabeler {
        SessionDeviceLabeler(name: "apple-foundation-models via Firebase AI Logic") { instructions, prompt in
            let session = ai.generativeModelSession(model: .systemModel(), instructions: instructions)
            // greedy, as in the measurement
            let r = try await session.respond(to: prompt, generating: LineLabelAnswer.self,
                                              options: FoundationModels.GenerationOptions(samplingMode: .greedy))
            guard r.rawResponse.modelVersion == appleOnDeviceModelVersion else {
                throw CCFirebaseError.notOnDevice(r.rawResponse.modelVersion)
            }
            return r.content
        }
    }
}

/// Configures Firebase. `appCheckDebug` installs the App Check debug provider (development only; the debug token is
/// registered in the Firebase project and kept in the vault, never in the repo). Must run before any Firebase call.
public func configureFirebase(options: FirebaseOptions? = nil, appCheckDebug: Bool) {
    if appCheckDebug { AppCheck.setAppCheckProviderFactory(AppCheckDebugProviderFactory()) }
    if let options { FirebaseApp.configure(options: options) } else { FirebaseApp.configure() }
}

/// Fetches Remote Config; any failure keeps the defaults from code (works offline).
public func fetchConfig() async -> (config: CCConfig, problems: [String]) {
    let rc = RemoteConfig.remoteConfig()
    let defaults = CCConfig.default.remoteDefaults
    rc.setDefaults(defaults as [String: NSObject])
    var problems: [String] = []
    do { _ = try await rc.fetchAndActivate() } catch { problems.append("fetch") }
    var values: [String: String] = [:]
    for k in defaults.keys { values[k] = rc.configValue(forKey: k).stringValue }
    let c = CCConfig(remoteValues: values, problems: &problems)
    return (c, problems)
}

/// The two route steps wired to Firebase AI Logic for the app.
public struct CounterCheckAI: Sendable {
    public let device: SessionDeviceLabeler
    public let cloud: JSONCloudLabeler
    public let config: CCConfig

    public init(config: CCConfig) {
        let ai = FirebaseAI.firebaseAI(backend: .googleAI())
        device = FirebaseDevice.labeler(ai: ai)
        cloud = JSONCloudLabeler(FirebaseCloudModel(ai: ai, name: config.cloudModel))
        self.config = config
    }

    /// Step 1, on the phone (no network needed).
    public func onDevice(card: ScheduleCard, lines: [Line], log: Logger? = nil) async -> Route.OnDevice {
        await Route.onDevice(card: card, lines: lines, device: device, log: log)
    }

    /// Step 2, when the user taps "Ask the cloud". Refused while the cloud switch is off.
    public func askCloud(_ route: Route.OnDevice, log: Logger? = nil) async -> (verdicts: [LineVerdict], cloud: Route.CloudStep) {
        guard config.cloudEnabled else { return (route.verdicts, Route.CloudStep(called: false, error: "cloud switched off")) }
        return await Route.askCloud(route, cloud: cloud, maxLines: config.cloudMaxLines, log: log)
    }
}
