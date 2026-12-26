import Foundation

public struct TrackPoint: Hashable, Sendable {
    public let time: Date
    public let coordinate: Coordinate
    public init(time: Date, coordinate: Coordinate) {
        self.time = time
        self.coordinate = coordinate
    }
}

/// How a trip is drawn and replayed, and how sure the drawing is (data contract §6).
public struct TripTrack: Sendable {
    public enum Fidelity: Sendable { case measured, shape, schematic, none }
    public struct Line: Sendable {
        public let path: [Coordinate]
        /// Dotted: this stretch was not recorded.
        public let isGuess: Bool
    }

    public let lines: [Line]
    public let fidelity: Fidelity
    public let hasGap: Bool
    private let start: Date
    private let end: Date
    private let points: [TrackPoint]
    private let path: [Coordinate]

    public init(_ trip: Trip, points raw: [TrackPoint]) {
        start = trip.departure
        end = trip.arrival
        let shape = trip.encodedRoute.map(Polyline.decode) ?? []
        // Fixes far from the stored route are jitter; TripLibre leaves them out when it draws, too.
        let near = shape.count < 2 ? raw : raw.filter { point in
            zip(shape, shape.dropFirst()).contains { point.coordinate.distance(toSegment: $0, $1) <= 100 }
        }
        points = near.count >= 2 ? near : []
        let ends = [trip.origin.coordinate, trip.destination.coordinate].compactMap { $0 }
        if shape.count >= 2 { path = shape } else if !points.isEmpty { path = points.map(\.coordinate) } else { path = ends.count == 2 ? ends : [] }
        hasGap = trip.hasGap
        if !points.isEmpty { fidelity = .measured } else if shape.count >= 2 { fidelity = .shape } else { fidelity = path.isEmpty ? .none : .schematic }
        lines = fidelity == .schematic ? [Line(path: path, isGuess: true)] : Self.split(path, hasGap: trip.hasGap, points: points)
    }

    public var isEmpty: Bool { path.isEmpty }
    public var coordinates: [Coordinate] { path }

    private var isDotted: Bool { lines.contains(where: \.isGuess) }

    public var caption: String {
        switch fidelity {
        case .measured: !hasGap ? "Recorded GPS" : isDotted ? "Recorded GPS, dotted where it went silent" : "Recorded GPS, silent for part of the trip"
        case .shape: hasGap && isDotted ? "Recorded route, dotted where GPS went silent; timing interpolated" : "Recorded route, timing interpolated"
        case .schematic: "Schematic: no GPS track"
        case .none: "No location was recorded for this trip"
        }
    }

    /// Cuts the route where one leg is a jump: at least 1 km and 8 times the usual leg, as TripLibre does. A stored route
    /// is simplified, so a straight stretch of a flight or railway is one long leg too; it is only a guess if the fixes
    /// themselves leave that much of it uncovered.
    private static func split(_ path: [Coordinate], hasGap: Bool, points: [TrackPoint]) -> [Line] {
        guard path.count >= 2 else { return [] }
        let legs = zip(path, path.dropFirst()).map { $0.distance(to: $1) }
        let limit = max(1000, 8 * legs.sorted()[legs.count / 2])
        guard hasGap else { return [Line(path: path, isGuess: false)] }
        var lines: [Line] = [], run = [path[0]]
        for (index, leg) in legs.enumerated() {
            let next = path[index + 1]
            if leg >= limit, silentStretch(from: path[index], to: next, length: leg, points) >= limit {
                if run.count > 1 { lines.append(Line(path: run, isGuess: false)) }
                lines.append(Line(path: [path[index], next], isGuess: true))
                run = [next]
            } else {
                run.append(next)
            }
        }
        if run.count > 1 { lines.append(Line(path: run, isGuess: false)) }
        return lines
    }

    /// The longest part of a leg, in metres, without a fix.
    private static func silentStretch(from a: Coordinate, to b: Coordinate, length: Double, _ points: [TrackPoint]) -> Double {
        let covered = points.map(\.coordinate).filter { $0.distance(toSegment: a, b) <= 100 }.map { min($0.distance(to: a), length) }
        let marks = ([0, length] + covered).sorted()
        return zip(marks, marks.dropFirst()).map { $1 - $0 }.max() ?? length
    }

    /// Where the dot is at a moment of the trip: between timed fixes when there are any, else at an even pace.
    public func position(at time: Date) -> Coordinate? {
        guard let first = path.first, let last = path.last else { return nil }
        if time <= start { return first }
        if time >= end { return last }
        guard points.isEmpty else {
            let timed = [TrackPoint(time: start, coordinate: first)] + points.filter { $0.time > start && $0.time < end }
                + [TrackPoint(time: end, coordinate: last)]
            for (a, b) in zip(timed, timed.dropFirst()) where time <= b.time {
                let span = b.time.timeIntervalSince(a.time)
                return span <= 0 ? b.coordinate : a.coordinate.interpolated(to: b.coordinate, time.timeIntervalSince(a.time) / span)
            }
            return last
        }
        let legs = zip(path, path.dropFirst()).map { $0.distance(to: $1) }
        var left = legs.reduce(0, +) * time.timeIntervalSince(start) / end.timeIntervalSince(start)
        for (index, leg) in legs.enumerated() {
            if left <= leg, leg > 0 { return path[index].interpolated(to: path[index + 1], left / leg) }
            left -= leg
        }
        return last
    }

    func distance(from place: Coordinate) -> Double? {
        zip(path, path.dropFirst()).map { place.distance(toSegment: $0, $1) }.min()
    }
}
