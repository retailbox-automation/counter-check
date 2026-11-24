import Foundation

/// Final label of a sheet line (route H2 of the core measurement). JSON values equal web/core.
public enum Label: String, Codable, Sendable, CaseIterable {
    case onSchedule = "ON_SCHEDULE"
    case addOn = "ADD_ON"
    case repairOrFee = "REPAIR_OR_FEE"
    case unknown = "UNKNOWN"
}

/// What a model (on the device or in the cloud) may answer; UNCLEAR = "cannot tell what the line is".
public enum ModelLabel: String, Codable, Sendable, CaseIterable {
    case onSchedule = "ON_SCHEDULE"
    case addOn = "ADD_ON"
    case repairOrFee = "REPAIR_OR_FEE"
    case unknown = "UNKNOWN"
    case unclear = "UNCLEAR"
}

/// Labels the cloud may return (the measured JSON schema).
public enum CloudLabel: String, Codable, Sendable, CaseIterable {
    case onSchedule = "ON_SCHEDULE"
    case addOn = "ADD_ON"
    case repairOrFee = "REPAIR_OR_FEE"
    case unclear = "UNCLEAR"
}

/// Who decided: code = strict card match, device = on-device model, cloud = cloud model, none = nobody.
public enum Source: String, Codable, Sendable {
    case code, device, cloud, none
}

public struct CardItem: Codable, Sendable, Equatable {
    public var name: String
    public var aliases: [String]
    public var page: Int?

    public init(name: String, aliases: [String], page: Int?) {
        self.name = name
        self.aliases = aliases
        self.page = page
    }
}

public struct NotDueItem: Codable, Sendable, Equatable {
    public var name: String
    public var aliases: [String]
    public var nextDueMileage: Int?
    public var page: Int?

    enum CodingKeys: String, CodingKey {
        case name, aliases, page
        case nextDueMileage = "next_due_mileage"
    }
}

/// What the factory schedule says is due at one mileage for one model year, with printed pages.
public struct ScheduleCard: Codable, Sendable, Equatable {
    public var make: String
    public var model: String
    public var year: Int
    public var mileage: Int
    public var items: [CardItem]
    public var notThisInterval: [NotDueItem]

    enum CodingKeys: String, CodingKey {
        case make, model, year, mileage, items
        case notThisInterval = "not_this_interval"
    }

    public init(make: String, model: String, year: Int, mileage: Int, items: [CardItem], notThisInterval: [NotDueItem] = []) {
        self.make = make
        self.model = model
        self.year = year
        self.mileage = mileage
        self.items = items
        self.notThisInterval = notThisInterval
    }

    public init(from decoder: any Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        make = try c.decode(String.self, forKey: .make)
        model = try c.decode(String.self, forKey: .model)
        year = try c.decode(Int.self, forKey: .year)
        mileage = try c.decode(Int.self, forKey: .mileage)
        items = try c.decode([CardItem].self, forKey: .items)
        notThisInterval = try c.decodeIfPresent([NotDueItem].self, forKey: .notThisInterval) ?? []
        guard (1950...2100).contains(year), (0...1_000_000).contains(mileage), !items.isEmpty, items.count <= 40,
              !make.isEmpty, !model.isEmpty else {
            throw DecodingError.dataCorrupted(.init(codingPath: c.codingPath, debugDescription: "schedule card out of range"))
        }
    }

    public static func decode(_ data: Data) throws -> ScheduleCard {
        try JSONDecoder().decode(ScheduleCard.self, from: data)
    }
}

public enum PriceFlag: String, Codable, Sendable {
    case ok, free, repaired, partial, missing, unreadable
    case noDecimal = "no_decimal"
}

/// One line of the dealer's sheet as read from the photo. Money is integer cents.
public struct SheetLine: Codable, Sendable, Equatable {
    public var lineId: String
    public var text: String
    public var priceCents: Int?
    public var priceFlag: PriceFlag
    public var priceMinCents: Int?
    public var priceMaxCents: Int?

    enum CodingKeys: String, CodingKey {
        case text
        case lineId = "line_id"
        case priceCents = "price_cents"
        case priceFlag = "price_flag"
        case priceMinCents = "price_min_cents"
        case priceMaxCents = "price_max_cents"
    }

    public init(lineId: String, text: String, priceToken: String) {
        let p = Price.parse(priceToken)
        self.lineId = lineId
        self.text = text
        priceCents = p.cents
        priceFlag = p.flag
        priceMinCents = p.min
        priceMaxCents = p.max
    }
}

public struct LineVerdict: Codable, Sendable, Equatable {
    public var lineId: String
    public var label: Label
    public var source: Source
    public var matchedItem: String?
    /// Printed page of the factory guide for the matched item.
    public var page: Int?

    enum CodingKeys: String, CodingKey {
        case label, source, page
        case lineId = "line_id"
        case matchedItem = "matched_item"
    }

    public init(lineId: String, label: Label, source: Source, matchedItem: String? = nil, page: Int? = nil) {
        self.lineId = lineId
        self.label = label
        self.source = source
        self.matchedItem = matchedItem
        self.page = page
    }
}

/// A sheet line as the router sees it.
public struct Line: Sendable, Equatable {
    public var id: String
    public var text: String
    /// false: the line has no readable price — never sent to the cloud (a name or note printed without a label).
    public var priced: Bool?

    public init(id: String, text: String, priced: Bool? = nil) {
        self.id = id
        self.text = text
        self.priced = priced
    }

    /// A sheet line as the router takes it.
    public init(_ l: SheetLine) {
        self.init(id: l.lineId, text: l.text, priced: l.priceFlag != .missing && l.priceFlag != .unreadable)
    }
}
