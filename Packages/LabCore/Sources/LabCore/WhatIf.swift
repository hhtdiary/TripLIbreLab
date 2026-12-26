import Foundation

/// A hypothetical answer about a recorded trip: what the person says, looking back, they would do. Not a prediction.
public struct WhatIfAnswer: Codable, Equatable, Sendable {
    public enum Condition: String, Codable, CaseIterable, Sendable {
        case asItWas, raining, hurry, bags
        public var label: String {
            switch self {
            case .asItWas: "As it was"
            case .raining: "Raining"
            case .hurry: "In a hurry"
            case .bags: "Carrying bags"
            }
        }
        var clause: String {
            switch self {
            case .asItWas: ""
            case .raining: "if raining, "
            case .hurry: "if in a hurry, "
            case .bags: "if carrying bags, "
            }
        }
    }
    public enum Choice: String, Codable, CaseIterable, Sendable {
        case same, mode, time, place, stay
        public var label: String {
            switch self {
            case .same: "Do the same again"
            case .mode: "Go another way"
            case .time: "Leave at another time"
            case .place: "Go somewhere else"
            case .stay: "Not go at all"
            }
        }
    }
    public enum Way: String, Codable, CaseIterable, Sendable {
        case bike, walk, drive, transit
        public var label: String { rawValue.prefix(1).uppercased() + rawValue.dropFirst() }
    }
    public struct Reply: Codable, Equatable, Sendable {
        public var choice: Choice?
        public var way: Way?
        public var shiftMinutes = 0
        public var place = ""
        public var reasons: [String] = []
        public init() {}
    }

    public static let reasons = ["Time", "Cost", "Effort", "Weather", "Habit", "Company", "No real choice"]

    /// Keyed by `Condition.rawValue`, so the saved JSON stays readable.
    public var replies: [String: Reply] = [:]
    public init() {}

    public subscript(_ condition: Condition) -> Reply {
        get { replies[condition.rawValue] ?? Reply() }
        set { replies[condition.rawValue] = newValue == Reply() ? nil : newValue }
    }

    public init?(json: String) {
        guard let value = try? JSONDecoder().decode(Self.self, from: Data(json.utf8)) else { return nil }
        self = value
    }

    /// Empty when nothing has been answered, which removes the saved entry.
    public var json: String {
        guard !replies.isEmpty else { return "" }
        let encoder = JSONEncoder()
        encoder.outputFormatting = .sortedKeys
        return (try? encoder.encode(self)).map { String(decoding: $0, as: UTF8.self) } ?? ""
    }

    /// Follows "I would": "bike; if raining, not go".
    public func summary(leaving: (Int) -> String) -> String {
        Condition.allCases.compactMap { condition in
            let reply = self[condition]
            guard let choice = reply.choice else { return nil }
            let words = switch choice {
            case .same: "do the same again"
            case .mode: reply.way.map { $0 == .transit ? "take transit" : $0.rawValue } ?? "go another way"
            case .time: "leave at \(leaving(reply.shiftMinutes))"
            case .place: reply.place.isEmpty ? "go somewhere else" : "go to \(reply.place)"
            case .stay: "not go"
            }
            return condition.clause + words
        }.joined(separator: "; ")
    }
}

/// The person's own usual speed on foot and by bike, from their recorded trips.
public struct Pace: Equatable, Sendable {
    public let metresPerMinute: Double
    public let tripCount: Int

    public init?(_ way: WhatIfAnswer.Way, from trips: [Trip]) {
        let modes: Set<String>, plausible: ClosedRange<Double>   // metres per minute
        switch way {
        case .bike: (modes, plausible) = (["bicycle"], 80...600)   // 5 to 36 km/h
        case .walk: (modes, plausible) = (["walk"], 35...115)   // 2 to 7 km/h
        case .drive, .transit: return nil   // traffic and timetables are not in the diary
        }
        let speeds = trips.compactMap { trip -> Double? in
            let minutes = trip.arrival.timeIntervalSince(trip.departure) / 60
            guard trip.modes.count == 1, modes.contains(trip.modes[0]), !trip.hasGap, trip.encodedRoute != nil,
                  let metres = trip.distance, metres >= 300, minutes >= 2 else { return nil }
            // GPS jitter between buildings stretches short walks, which would make everyone a runner.
            let speed = metres / minutes
            return plausible.contains(speed) ? speed : nil
        }.sorted()
        guard !speeds.isEmpty else { return nil }
        let middle = speeds.count / 2
        metresPerMinute = speeds.count % 2 == 1 ? speeds[middle] : (speeds[middle - 1] + speeds[middle]) / 2
        tripCount = speeds.count
    }

    public func minutes(for metres: Double) -> Int { max(1, Int((metres / metresPerMinute).rounded())) }
}
