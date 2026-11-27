import CCCore
import FirebaseAppCheck
import FirebaseCore
import Foundation

/// Reads a shared schedule card `cards/{key}` from Firestore over REST with the App Check token (Firestore enforces
/// App Check; the rules allow only `get` on shared cards). REST keeps the app free of the Firestore SDK for one read.
public enum SharedCards {
    public enum Failure: Error, Equatable, Sendable {
        case notConfigured
        case appCheck(String)
        case http(Int)
        case network(String)
        case malformed
    }

    public struct Fetch: Sendable {
        public var card: StoredCard?
        /// HTTP status of the read (200 found, 404 not seeded).
        public var status: Int
        public var ms: Int
    }

    /// `withAppCheck: false` is for the enforcement check only (the read must then be refused).
    public static func get(key: String, withAppCheck: Bool = true) async -> Result<Fetch, Failure> {
        guard CardKey.isKey(key) else { return .failure(.malformed) }
        guard let app = FirebaseApp.app(), let project = app.options.projectID else { return .failure(.notConfigured) }
        let apiKey = app.options.apiKey ?? ""
        var c = URLComponents(string: "https://firestore.googleapis.com/v1/projects/\(project)/databases/(default)/documents/cards/\(key)")!
        c.queryItems = [URLQueryItem(name: "key", value: apiKey)]
        var req = URLRequest(url: c.url!, timeoutInterval: 15)
        if let bundle = Bundle.main.bundleIdentifier { req.setValue(bundle, forHTTPHeaderField: "X-Ios-Bundle-Identifier") }
        if withAppCheck {
            do {
                let t = try await AppCheck.appCheck().token(forcingRefresh: false)
                req.setValue(t.token, forHTTPHeaderField: "X-Firebase-AppCheck")
            } catch {
                return .failure(.appCheck(String(describing: type(of: error))))
            }
        }
        let t0 = Date()
        do {
            let (data, resp) = try await URLSession.shared.data(for: req)
            let ms = Int(Date().timeIntervalSince(t0) * 1000)
            let status = (resp as? HTTPURLResponse)?.statusCode ?? 0
            if status == 404 { return .success(Fetch(card: nil, status: status, ms: ms)) }
            guard status == 200 else { return .failure(.http(status)) }
            guard let card = CardDoc.fromREST(key: key, json: data) else { return .failure(.malformed) }
            return .success(Fetch(card: card, status: status, ms: ms))
        } catch {
            return .failure(.network((error as NSError).domain + " \((error as NSError).code)"))
        }
    }
}
