import Foundation

/// Why a chosen file can't be opened, in words for the person who chose it (data contract §2).
public enum TravelFileError: Error, Equatable, LocalizedError {
    case notSQLite, damaged, notTripLibre, unsupportedVersion

    public var errorDescription: String? {
        switch self {
        case .notSQLite: "This file is not a SQLite database. Choose travel.sqlite from a TripLibre export."
        case .damaged: "The file could not be opened as a TripLibre database. It may be damaged. Try exporting again."
        case .notTripLibre: "This SQLite file is not a TripLibre export. Some of its expected tables are missing."
        case .unsupportedVersion: "This file has no TripLibre version number, so Lab can’t read it safely."
        }
    }
}

/// A TripLibre export, opened read-only. Free-text columns (notes, addresses, audit log) are never read.
public final class TravelFile {
    /// The newest TripLibre schema `docs/sqlite-data-contract.md` describes.
    public static let checkedSchema = 6

    public let schemaVersion: Int
    public let trips: [Trip]
    public private(set) var days: [DayKey] = []
    private var tripsByDay: [DayKey: [Trip]] = [:]
    private let db: SQLiteConnection
    private let hasTrackPoints: Bool

    public var isNewerThanChecked: Bool { schemaVersion > Self.checkedSchema }

    private static let required: [String: Set<String>] = [
        "places": ["id", "name", "lat", "lon", "category", "merged_into"],
        "visits": ["id", "place_id", "arrival_ts", "departure_ts", "lat", "lon", "purpose", "user_status", "deleted", "tz"],
        "trips": ["id", "origin_visit_id", "destination_visit_id", "origin_place_id", "destination_place_id", "departure_ts",
                  "arrival_ts", "distance_m", "mode_auto", "mode_user", "purpose", "route_polyline", "has_gap", "user_status",
                  "deleted", "tz"],
    ]

    public init(_ url: URL) throws {
        let file = try FileHandle(forReadingFrom: url)
        let header = try file.read(upToCount: 16)
        try file.close()
        guard header == Data("SQLite format 3\0".utf8) else { throw TravelFileError.notSQLite }
        do {
            db = try SQLiteConnection.readOnly(url)
            guard try db.query("PRAGMA quick_check").first?.text("quick_check") == "ok" else { throw TravelFileError.damaged }
        } catch {
            throw TravelFileError.damaged
        }
        for (table, columns) in Self.required {
            guard let found = try? db.columns(of: table), columns.isSubset(of: found) else { throw TravelFileError.notTripLibre }
        }
        schemaVersion = db.userVersion
        guard schemaVersion >= 1 else { throw TravelFileError.unsupportedVersion }
        let pointColumns = (try? db.columns(of: "raw_location_points")) ?? []
        hasTrackPoints = pointColumns.isSuperset(of: ["ts", "lat", "lon", "source"])
        do { trips = try Self.readTrips(db) } catch { throw TravelFileError.damaged }
        tripsByDay = Dictionary(grouping: trips) { DayKey($0.departure, in: $0.timeZone) }
        days = tripsByDay.keys.sorted()
    }

    /// Every trip and stop a note can be written about, on any day.
    public private(set) lazy var recordIDs = Set(trips.flatMap { [$0.id, $0.destination.id] })

    public func tripCount(on key: DayKey) -> Int { tripsByDay[key]?.count ?? 0 }

    public func day(_ key: DayKey) -> DiaryDay {
        let trips = tripsByDay[key] ?? []
        return DiaryDay(key: key, timeZone: trips.first?.timeZone ?? .current, trips: trips)
    }

    /// Timestamped GPS fixes recorded during a trip. Always asked for one trip at a time: the table can be huge.
    public func trackPoints(during trip: Trip) -> [TrackPoint] {
        guard hasTrackPoints else { return [] }
        let rows = try? db.query("""
            SELECT ts, lat, lon FROM raw_location_points
            WHERE ts >= ? AND ts <= ? AND source != 'stationary_marker' ORDER BY ts
            """, [trip.departure.timeIntervalSince1970, trip.arrival.timeIntervalSince1970])
        return (rows ?? []).compactMap { row in
            guard let ts = row.double("ts"), let place = Self.coordinate(row, "lat", "lon") else { return nil }
            return TrackPoint(time: Date(timeIntervalSince1970: ts), coordinate: place)
        }
    }

    // MARK: Reading

    private struct Place { let id: String, name: String?, category: String?, coordinate: Coordinate?, mergedInto: String? }
    private struct Visit { let placeID: String?, arrival: Date, departure: Date?, coordinate: Coordinate?, zone: TimeZone? }

    private static func coordinate(_ row: Row, _ lat: String, _ lon: String) -> Coordinate? {
        guard let a = row.double(lat), let b = row.double(lon), abs(a) <= 90, abs(b) <= 180 else { return nil }
        return Coordinate(a, b)
    }

    private static func readTrips(_ db: SQLiteConnection) throws -> [Trip] {
        var places: [String: Place] = [:]
        // `deleted` came with schema v2; older files can't have deleted places.
        let onlyKept = try db.columns(of: "places").contains("deleted") ? " WHERE deleted = 0" : ""
        for row in try db.query("SELECT id, name, lat, lon, category, merged_into FROM places" + onlyKept) {
            guard let id = row.text("id") else { continue }
            let name = row.text("name").flatMap { $0.trimmingCharacters(in: .whitespaces).isEmpty ? nil : $0 }
            places[id] = Place(id: id, name: name, category: row.text("category"),
                               coordinate: coordinate(row, "lat", "lon"), mergedInto: row.text("merged_into"))
        }
        func place(_ id: String?) -> Place? {
            var found = id.flatMap { places[$0] }
            for _ in 0..<10 {   // a bound, in case merges ever point in a circle
                guard let next = found?.mergedInto else { break }
                found = places[next]   // nothing, if the place it was merged into has since been deleted
            }
            return found
        }

        var visits: [String: Visit] = [:]
        for row in try db.query("SELECT id, place_id, arrival_ts, departure_ts, lat, lon, tz FROM visits WHERE deleted = 0") {
            guard let id = row.text("id"), let arrival = row.double("arrival_ts") else { continue }
            visits[id] = Visit(placeID: row.text("place_id"), arrival: Date(timeIntervalSince1970: arrival),
                               departure: row.double("departure_ts").map { Date(timeIntervalSince1970: $0) },
                               coordinate: coordinate(row, "lat", "lon"), zone: row.text("tz").flatMap(TimeZone.init(identifier:)))
        }

        var segments: [String: [String]] = [:]
        if try db.columns(of: "trip_segments").isSuperset(of: ["trip_id", "seq", "mode_auto", "mode_user"]) {
            for row in try db.query("""
                SELECT trip_id, COALESCE(mode_user, mode_auto, 'unknown') AS mode FROM trip_segments ORDER BY trip_id, seq
                """) {
                guard let id = row.text("trip_id"), let mode = row.text("mode"), segments[id]?.last != mode else { continue }
                segments[id, default: []].append(mode)
            }
        }

        return try db.query("""
            SELECT id, origin_visit_id, destination_visit_id, origin_place_id, destination_place_id, departure_ts, arrival_ts,
                   distance_m, COALESCE(mode_user, mode_auto, 'unknown') AS mode, route_polyline, has_gap, tz
            FROM trips WHERE deleted = 0 ORDER BY departure_ts, id
            """).compactMap { row in
            guard let id = row.text("id"), let leave = row.double("departure_ts"), let arrive = row.double("arrival_ts") else { return nil }
            let departure = Date(timeIntervalSince1970: leave), arrival = Date(timeIntervalSince1970: max(leave, arrive))
            let from = row.text("origin_visit_id").flatMap { visits[$0] }, to = row.text("destination_visit_id").flatMap { visits[$0] }
            let route = row.text("route_polyline")
            func shape() -> [Coordinate] { route.map(Polyline.decode) ?? [] }   // decoded only when nothing better is known
            func stop(_ visit: Visit?, _ visitID: String?, _ placeID: String?, isOrigin: Bool) -> Stop {
                let known = place(visit?.placeID ?? placeID)
                return Stop(
                    id: visit == nil ? "trip:\(id)\(isOrigin ? ":origin" : "")" : visitID ?? "trip:\(id)",
                    placeID: known?.id, name: known?.name ?? PlaceName.label(known?.category),
                    category: known?.category,
                    coordinate: visit?.coordinate ?? known?.coordinate ?? (isOrigin ? shape().first : shape().last),
                    arrival: visit?.arrival ?? (isOrigin ? departure : arrival),
                    departure: visit == nil ? (isOrigin ? departure : arrival) : visit?.departure)
            }
            let segmentModes = segments[id] ?? []
            return Trip(
                id: id, departure: departure, arrival: arrival,
                timeZone: row.text("tz").flatMap(TimeZone.init(identifier:)) ?? from?.zone ?? .current,
                origin: stop(from, row.text("origin_visit_id"), row.text("origin_place_id"), isOrigin: true),
                destination: stop(to, row.text("destination_visit_id"), row.text("destination_place_id"), isOrigin: false),
                modes: segmentModes.count > 1 ? segmentModes : [row.text("mode") ?? "unknown"],
                distance: row.double("distance_m"), encodedRoute: route, hasGap: row.int("has_gap") == 1)
        }
    }
}
