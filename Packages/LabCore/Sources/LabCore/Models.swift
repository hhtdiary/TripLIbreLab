import Foundation

/// Somewhere the person stayed, as TripLibre recorded it.
public struct Stop: Identifiable, Hashable, Sendable {
    /// The visit's ID, or `trip:<trip id>` when an imported or manual trip has no visit at its end.
    public let id: String
    public let placeID: String?
    public let name: String
    public let category: String?
    public let coordinate: Coordinate?
    public let arrival: Date
    /// nil = still there when the diary was exported.
    public let departure: Date?

    public init(id: String, placeID: String?, name: String, category: String?, coordinate: Coordinate?, arrival: Date, departure: Date?) {
        self.id = id
        self.placeID = placeID
        self.name = name
        self.category = category
        self.coordinate = coordinate
        self.arrival = arrival
        self.departure = departure
    }
}

public struct Trip: Identifiable, Hashable, Sendable {
    public let id: String
    public let departure: Date
    public let arrival: Date
    public let timeZone: TimeZone
    public let origin: Stop
    public let destination: Stop
    /// Travel modes in order, repeats collapsed. Always at least one.
    public let modes: [String]
    public let distance: Double?
    public let encodedRoute: String?
    public let hasGap: Bool

    public var minutes: Int { max(0, Int((arrival.timeIntervalSince(departure) / 60).rounded())) }

    /// "Walk, subway, walk"
    public var modeText: String {
        let words = modes.map(ModeName.label)
        return ([words[0]] + words.dropFirst().map { $0.lowercased() }).joined(separator: ", ")
    }
}

public enum ModeName {
    private static let labels = [
        "bicycle": "Bike", "ebike": "E-bike", "car_driver": "Drive", "car_passenger": "Car ride", "light_rail": "Light rail",
        "commuter_rail": "Commuter rail", "intercity_rail": "Train", "airplane": "Flight", "unknown": "Mode not known",
    ]
    /// Codes from a newer TripLibre are shown as they are, never rejected.
    public static func label(_ code: String) -> String { labels[code] ?? readable(code) }
    static func readable(_ code: String) -> String {
        let words = code.replacingOccurrences(of: "_", with: " ")
        return words.prefix(1).uppercased() + words.dropFirst()
    }
}

/// What to call a place the person never named: its category, never its coordinates.
enum PlaceName {
    static func label(_ category: String?) -> String {
        switch category {
        case nil, "other": "Unnamed place"
        case "work_school": "Work or school"
        case "friend_family": "Friend or family"
        case let code?: ModeName.readable(code)
        }
    }
}

/// A calendar date, `YYYY-MM-DD`, in the time zone the trip was made in.
public struct DayKey: Hashable, Comparable, Sendable, CustomStringConvertible {
    public let text: String
    public init(_ text: String) { self.text = text }
    public init(_ date: Date, in zone: TimeZone) {
        let parts = Self.calendar(zone).dateComponents([.year, .month, .day], from: date)
        text = String(format: "%04d-%02d-%02d", parts.year ?? 0, parts.month ?? 0, parts.day ?? 0)
    }
    public var description: String { text }
    public static func < (a: DayKey, b: DayKey) -> Bool { a.text < b.text }

    public func start(in zone: TimeZone) -> Date {
        let parts = text.split(separator: "-").compactMap { Int($0) }
        guard parts.count == 3 else { return .distantPast }
        return Self.calendar(zone).date(from: DateComponents(year: parts[0], month: parts[1], day: parts[2])) ?? .distantPast
    }

    public func end(in zone: TimeZone) -> Date {
        Self.calendar(zone).date(byAdding: .day, value: 1, to: start(in: zone)) ?? .distantFuture
    }

    static func calendar(_ zone: TimeZone) -> Calendar {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = zone
        return calendar
    }
}

public struct DiaryDay: Sendable {
    public let key: DayKey
    public let timeZone: TimeZone
    public let trips: [Trip]

    public init(key: DayKey, timeZone: TimeZone, trips: [Trip]) {
        self.key = key
        self.timeZone = timeZone
        self.trips = trips
    }

    /// Where the day began, then every trip's destination.
    public var stops: [Stop] { (trips.first.map { [$0.origin] } ?? []) + trips.map(\.destination) }

    /// The time span whose photos belong to this day: local midnight to midnight, and on past midnight (for at most
    /// six hours) when the last trip ended after it.
    public var photoWindow: DateInterval {
        let start = key.start(in: timeZone), midnight = key.end(in: timeZone)
        guard let last = trips.last, last.arrival > midnight else { return DateInterval(start: start, end: max(start, midnight)) }
        let limit = last.arrival.addingTimeInterval(6 * 3600)
        return DateInterval(start: start, end: max(last.arrival, min(last.destination.departure ?? limit, limit)))
    }
}
