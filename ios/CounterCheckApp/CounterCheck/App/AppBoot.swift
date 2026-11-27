import CCCore
import CCFirebase
import Foundation

/// Launch options (UserDefaults argument domain, e.g. `-CCShowTouches YES`).
struct LaunchOptions {
    /// Draw a ring where the screen is touched (recordings of the walkthrough).
    var showTouches: Bool
    /// Development: after the card loads, read it once more without the App Check header (must be refused while
    /// App Check is enforced for Firestore) and log both statuses.
    var firestoreCheck: Bool
    /// Development: log the printed total as read and the difference from the lines (amounts of the sample sheet only;
    /// off by default because the log otherwise carries counts only).
    var debugTotals: Bool

    init(defaults: UserDefaults = .standard) {
        showTouches = defaults.bool(forKey: "CCShowTouches")
        firestoreCheck = defaults.bool(forKey: "CCFirestoreCheck")
        debugTotals = defaults.bool(forKey: "CCDebugTotals")
    }
}

enum CCFirebaseProbe {
    static func readWithoutAppCheck(_ key: String) async -> String {
        switch await SharedCards.get(key: key, withAppCheck: false) {
        case .success(let f): return "status_\(f.status)"
        case .failure(let e): return "\(e)"
        }
    }
}

@MainActor
enum AppBoot {
    static var isUnitTest: Bool {
        let env = ProcessInfo.processInfo.environment
        return env["XCTestConfigurationFilePath"] != nil || env["XCTestBundlePath"] != nil
    }

    static func makeModel(options: LaunchOptions) -> AppModel {
        let hasPlist = Bundle.main.path(forResource: "GoogleService-Info", ofType: "plist") != nil
        let useFirebase = hasPlist && !isUnitTest
        if useFirebase {
            #if DEBUG
            configureFirebase(appCheckDebug: true)
            #else
            configureFirebase(appCheckDebug: false)
            #endif
        }
        let engine: any CheckEngine = useFirebase ? FirebaseEngine(config: .default) : DeviceOnlyEngine()
        let model = AppModel(engine: engine, firebaseConfigured: useFirebase)
        model.firestoreCheck = options.firestoreCheck
        model.debugTotals = options.debugTotals
        AppLog.line("CC-BOOT", ["firebase": useFirebase ? "configured" : "absent", "device": engine.deviceName,
                                "cloud_model": engine.cloudModel ?? "none"])
        if isUnitTest { return model }
        Task {
            if useFirebase {
                let (c, problems) = await fetchConfig()
                model.engine = FirebaseEngine(config: c)
                AppLog.line("CC-CONFIG", ["cloud_model": c.cloudModel, "cloud_enabled": "\(c.cloudEnabled)",
                                          "cloud_max_lines": "\(c.cloudMaxLines)", "problems": problems.isEmpty ? "-" : problems.joined(separator: ",")])
            }
            await model.loadCard()
        }
        return model
    }
}
