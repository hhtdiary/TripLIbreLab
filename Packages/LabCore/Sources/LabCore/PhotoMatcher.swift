import Foundation

/// What Lab knows about a photo in the library: never the picture itself.
public struct PhotoRef: Identifiable, Hashable, Sendable {
    public let id: String
    public let taken: Date
    public let coordinate: Coordinate?
    public init(id: String, taken: Date, coordinate: Coordinate?) {
        self.id = id
        self.taken = taken
        self.coordinate = coordinate
    }
}

public struct PlacedPhoto: Identifiable, Hashable, Sendable {
    public enum Spot: Hashable, Sendable {
        case stop(String)
        case trip(String)
        /// Taken that day, but not tied to a stop or trip.
        case day
    }
    public let photo: PhotoRef
    public let spot: Spot
    public var id: String { photo.id }
}

/// Finds which stop or trip each photo belongs to: by time first, with the photo's own location as a check.
public enum PhotoMatcher {
    public static let stopRadius = 500.0
    public static let routeRadius = 1000.0

    public static func place(_ photos: [PhotoRef], in day: DiaryDay, tracks: [String: TripTrack]) -> [PlacedPhoto] {
        photos.sorted { ($0.taken, $0.id) < ($1.taken, $1.id) }.map { PlacedPhoto(photo: $0, spot: spot($0, day, tracks)) }
    }

    private static func spot(_ photo: PhotoRef, _ day: DiaryDay, _ tracks: [String: TripTrack]) -> PlacedPhoto.Spot {
        if let trip = day.trips.first(where: { photo.taken >= $0.departure && photo.taken < $0.arrival }) {
            guard let place = photo.coordinate, let track = tracks[trip.id] else { return .trip(trip.id) }
            // A straight guess or a silent stretch says little about where the person was, so distance is no evidence.
            let isSure = !trip.hasGap && (track.fidelity == .measured || track.fidelity == .shape)
            if isSure, let away = track.distance(from: place), away > routeRadius { return .day }
            return .trip(trip.id)
        }
        // The latest stop reached before the photo, unless the person had already left it.
        guard let stop = day.stops.last(where: { photo.taken >= $0.arrival }), stop.departure.map({ photo.taken <= $0 }) ?? true else { return .day }
        if let place = photo.coordinate, let known = stop.coordinate, place.distance(to: known) > stopRadius { return .day }
        return .stop(stop.id)
    }
}
