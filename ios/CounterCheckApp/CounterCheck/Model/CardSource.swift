import CCCore
import CCFirebase
import Foundation

/// A vehicle with a schedule card we have checked by eye against the factory guide.
struct Vehicle: Hashable, Identifiable {
    var make: String
    var model: String
    var year: Int
    var mileage: Int
    var key: String { CardKey.key(make: make, model: model, year: year, mileage: mileage) }
    var id: String { key }
    var title: String { "\(year) \(make) \(model)" }

    /// Cards seeded to Firestore `cards/` after an eye check against the PDF (see the repository README).
    static let catalog: [Vehicle] = [
        Vehicle(make: "Lexus", model: "RX 350", year: 2024, mileage: 20000),
        Vehicle(make: "Toyota", model: "RAV4", year: 2024, mileage: 30000),
    ]
}

/// Where the card on screen came from.
enum CardOrigin: Equatable {
    case firestore(ms: Int)
    case savedOnPhone
    case bundledSample

    var text: String {
        switch self {
        case .firestore: "Firestore, with App Check"
        case .savedOnPhone: "saved on this iPhone (offline)"
        case .bundledSample: "the sample card shipped with the app"
        }
    }
}

enum CardLoad: Equatable {
    case idle
    case loading
    case ready(StoredCard, CardOrigin)
    case missing
    case failed(String)
}

/// Firestore first (App Check), then the copy saved on this phone by the last successful read. Without a Firebase
/// config: the sample card in the app bundle (the same card as in Firestore).
struct CardSource: Sendable {
    let firebase: Bool

    func load(_ v: Vehicle) async -> (CardLoad, String?) {
        guard firebase else {
            if let c = Self.bundled(v.key) { return (.ready(c, .bundledSample), nil) }
            return (.missing, nil)
        }
        switch await SharedCards.get(key: v.key) {
        case .success(let f):
            if let c = f.card {
                Self.save(c)
                return (.ready(c, .firestore(ms: f.ms)), "status=\(f.status)")
            }
            // a Firebase project of your own has no seeded cards: use the sample card shipped with the app, and say so
            if let c = Self.bundled(v.key) { return (.ready(c, .bundledSample), "status=\(f.status) bundled") }
            return (.missing, "status=\(f.status)")
        case .failure(let e):
            if let c = Self.saved(v.key) { return (.ready(c, .savedOnPhone), "error=\(e)") }
            if let c = Self.bundled(v.key) { return (.ready(c, .bundledSample), "error=\(e) bundled") }
            return (.failed("Could not read the schedule card (\(e))."), "error=\(e)")
        }
    }

    static func bundled(_ key: String) -> StoredCard? {
        guard let url = Bundle.main.url(forResource: "card-\(key)", withExtension: "json"),
              let data = try? Data(contentsOf: url), let card = try? ScheduleCard.decode(data), CardKey.key(card) == key else { return nil }
        return StoredCard(card: card, key: key, verified: true, cardModel: "gemini-4-hydrogen")
    }

    static func cacheURL(_ key: String) -> URL {
        let dir = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0].appendingPathComponent("cards")
        try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        return dir.appendingPathComponent("\(key).json")
    }

    static func save(_ c: StoredCard) {
        let doc: [String: Any] = ["card": (try? JSONSerialization.jsonObject(with: JSONEncoder().encode(c.card))) ?? [:],
                                  "verified": c.verified, "card_model": c.cardModel]
        if let data = try? JSONSerialization.data(withJSONObject: doc) { try? data.write(to: cacheURL(c.key), options: .atomic) }
    }

    static func saved(_ key: String) -> StoredCard? {
        guard let data = try? Data(contentsOf: cacheURL(key)),
              let doc = (try? JSONSerialization.jsonObject(with: data)) as? [String: Any],
              let cardObj = doc["card"], let cardData = try? JSONSerialization.data(withJSONObject: cardObj),
              let card = try? ScheduleCard.decode(cardData), CardKey.key(card) == key else { return nil }
        return StoredCard(card: card, key: key, verified: doc["verified"] as? Bool == true, cardModel: doc["card_model"] as? String ?? "")
    }
}
