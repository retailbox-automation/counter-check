import Foundation

/// A schedule card as stored in Firestore `cards/{key}` (same document as web/core/src/firestore.ts): the card is one
/// JSON string `card_json`, checked against its key and its own fields on every read.
public struct StoredCard: Sendable, Equatable {
    public var card: ScheduleCard
    public var key: String
    /// Checked by a person against the factory guide (only cards we seed); a card built for the user is never verified.
    public var verified: Bool
    public var cardModel: String

    public init(card: ScheduleCard, key: String, verified: Bool, cardModel: String) {
        self.card = card
        self.key = key
        self.verified = verified
        self.cardModel = cardModel
    }
}

public enum CardDoc {
    public static let maxCardJSON = 24000

    /// The card in a Firestore REST document (`{"fields": {"card_json": {"stringValue": …}, …}}`), or nil if the
    /// document is malformed or does not belong to its key.
    public static func fromREST(key: String, json: Data) -> StoredCard? {
        guard let doc = (try? JSONSerialization.jsonObject(with: json)) as? [String: Any],
              let f = doc["fields"] as? [String: Any] else { return nil }
        func string(_ k: String) -> String? { (f[k] as? [String: Any])?["stringValue"] as? String }
        func int(_ k: String) -> Int? {
            guard let v = f[k] as? [String: Any] else { return nil }
            if let s = v["integerValue"] as? String { return Int(s) }
            return (v["integerValue"] as? NSNumber)?.intValue
        }
        func bool(_ k: String) -> Bool? { (f[k] as? [String: Any])?["booleanValue"] as? Bool }
        guard let cardJSON = string("card_json"), cardJSON.utf16.count <= maxCardJSON,
              let card = try? ScheduleCard.decode(Data(cardJSON.utf8)) else { return nil }
        guard CardKey.key(card) == key, string("make") == card.make, string("model") == card.model,
              int("year") == card.year, int("mileage") == card.mileage else { return nil }
        return StoredCard(card: card, key: key, verified: bool("verified") == true, cardModel: string("card_model") ?? "")
    }
}
