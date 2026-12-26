import Foundation

/// Something the person wrote. Lives only in Lab's own database.
public struct DiaryEntry: Identifiable, Equatable, Sendable {
    public enum Kind: String, Sendable {
        /// The day's name and text.
        case day
        /// A line about one stop.
        case stop
        /// A hypothetical answer about one trip (JSON in `body`).
        case whatIf = "what_if"
    }

    public let id: String
    public var kind: Kind
    public var day: DayKey
    public var title: String
    public var body: String
    public var anchor: RecordAnchor?

    public init(id: String = UUID().uuidString.lowercased(), kind: Kind, day: DayKey, title: String = "", body: String = "", anchor: RecordAnchor? = nil) {
        self.id = id
        self.kind = kind
        self.day = day
        self.title = title
        self.body = body
        self.anchor = anchor
    }

    public var isBlank: Bool { (title + body).trimmingCharacters(in: .whitespacesAndNewlines).isEmpty }
}

/// Enough about a stop or trip to find it again after TripLibre has rebuilt its records under new IDs.
public struct RecordAnchor: Equatable, Sendable {
    public var recordID: String
    public var start: Date
    public var end: Date?
    public var coordinate: Coordinate?
    public var placeID: String?
    /// Kept so a loose note can still say where it was written about.
    public var label: String

    public init(recordID: String, start: Date, end: Date?, coordinate: Coordinate?, placeID: String?, label: String) {
        self.recordID = recordID
        self.start = start
        self.end = end
        self.coordinate = coordinate
        self.placeID = placeID
        self.label = label
    }

    public init(_ stop: Stop) {
        self.init(recordID: stop.id, start: stop.arrival, end: stop.departure, coordinate: stop.coordinate, placeID: stop.placeID, label: stop.name)
    }

    public init(_ trip: Trip) {
        self.init(recordID: trip.id, start: trip.departure, end: trip.arrival, coordinate: trip.destination.coordinate,
                  placeID: trip.destination.placeID, label: "\(trip.origin.name) to \(trip.destination.name)")
    }

    /// How well this matches another record: the share of the shorter time span both cover, or 0 for "not the same".
    func match(_ other: RecordAnchor) -> Double {
        let samePlace = placeID != nil && placeID == other.placeID
        let near = coordinate.flatMap { a in other.coordinate.map { a.distance(to: $0) <= 300 } } ?? false
        guard samePlace || near else { return 0 }
        // An open-ended stay is compared over a day at most.
        let endA = end ?? max(start.addingTimeInterval(86_400), other.end ?? start), endB = other.end ?? max(other.start.addingTimeInterval(86_400), end ?? other.start)
        let shared = min(endA, endB).timeIntervalSince(max(start, other.start))
        let shorter = min(endA.timeIntervalSince(start), endB.timeIntervalSince(other.start))
        if shorter <= 0 { return shared >= 0 ? 1 : 0 }
        let share = shared / shorter
        return share >= 0.5 ? share : 0
    }
}

/// Ties entries to the records of a day. Pure, so nothing is lost if it finds no match.
public enum EntryLinker {
    public static func link(_ entries: [DiaryEntry], to records: [RecordAnchor]) -> (linked: [String: DiaryEntry], loose: [DiaryEntry]) {
        var linked: [String: DiaryEntry] = [:], waiting: [DiaryEntry] = []
        let ids = Set(records.map(\.recordID))
        for entry in entries {
            if let id = entry.anchor?.recordID, ids.contains(id), linked[id] == nil { linked[id] = entry } else { waiting.append(entry) }
        }
        // Best matches first, so two notes never fight over one stop by the order they were written in.
        let pairs = waiting.flatMap { entry in
            records.map { (entry: entry, id: $0.recordID, score: entry.anchor?.match($0) ?? 0) }
        }.filter { $0.score > 0 }.sorted { ($0.score, $1.entry.id) > ($1.score, $0.entry.id) }
        var placed: Set<String> = []
        for pair in pairs where linked[pair.id] == nil && !placed.contains(pair.entry.id) {
            linked[pair.id] = pair.entry
            placed.insert(pair.entry.id)
        }
        return (linked, waiting.filter { !placed.contains($0.id) })
    }
}

/// The diary's own database. Local only.
public final class DiaryStore {
    public struct DaySummary: Equatable, Sendable {
        public var title = ""
        public var hasWriting = false
    }

    private let db: SQLiteConnection

    private static let migrations = [
        """
        CREATE TABLE entries (
            id          TEXT PRIMARY KEY,
            kind        TEXT NOT NULL,
            day         TEXT NOT NULL,
            title       TEXT NOT NULL DEFAULT '',
            body        TEXT NOT NULL DEFAULT '',
            record_id   TEXT,
            start_ts    REAL,
            end_ts      REAL,
            lat         REAL,
            lon         REAL,
            place_id    TEXT,
            label       TEXT,
            created_at  REAL NOT NULL,
            updated_at  REAL NOT NULL
        );
        CREATE INDEX idx_entries_day ON entries(day);
        CREATE UNIQUE INDEX idx_entries_one_per_day ON entries(day) WHERE kind = 'day';
        CREATE TABLE hidden_photos (
            asset_id    TEXT PRIMARY KEY,
            hidden_at   REAL NOT NULL
        );
        """,
    ]

    public enum StoreError: Error, LocalizedError {
        case newerVersion
        public var errorDescription: String? { "This diary was saved by a newer version of Lab. Update the app to open it." }
    }

    public init(_ url: URL) throws {
        db = try SQLiteConnection.readWrite(url)
        let current = db.userVersion
        guard current <= Self.migrations.count else { throw StoreError.newerVersion }
        for version in current..<Self.migrations.count {
            try db.transaction {
                try db.execute(Self.migrations[version])
                try db.execute("PRAGMA user_version = \(version + 1)")
            }
        }
    }

    /// Entries of one kind that belong to a day, plus any about one of `records` or about a moment inside `span`, whatever
    /// day they were written on.
    public func entries(_ kind: DiaryEntry.Kind, day: DayKey, span: DateInterval? = nil, records: [String] = []) throws -> [DiaryEntry] {
        let marks = Array(repeating: "?", count: records.count).joined(separator: ", ")
        return try db.query("""
            SELECT * FROM entries WHERE kind = ? AND (day = ? OR (start_ts >= ? AND start_ts < ?) OR record_id IN (\(marks)))
            ORDER BY start_ts, created_at
            """, [kind.rawValue, day.text, span?.start.timeIntervalSince1970, span?.end.timeIntervalSince1970] + records).compactMap(Self.entry)
    }

    /// Ties entries to the records of a day's page, and saves any new ID or date so they are found directly next time.
    /// `existing` holds the IDs on every day: an entry whose record is now on another page belongs there, not here.
    public func attach(_ kind: DiaryEntry.Kind, to records: [RecordAnchor], day: DayKey, span: DateInterval?,
                       existing: Set<String>) throws -> (linked: [String: DiaryEntry], loose: [DiaryEntry]) {
        let here = Set(records.map(\.recordID))
        let found = try entries(kind, day: day, span: span, records: records.map(\.recordID)).filter { entry in
            guard let id = entry.anchor?.recordID else { return true }
            return here.contains(id) || !existing.contains(id)
        }
        var (linked, loose) = EntryLinker.link(found, to: records)
        for record in records {
            guard var entry = linked[record.recordID], entry.anchor?.recordID != record.recordID || entry.day != day else { continue }
            entry.anchor = record
            entry.day = day
            try save(entry)
            linked[record.recordID] = entry
        }
        loose.removeAll { $0.day != day }
        return (linked, loose)
    }

    private static func entry(_ row: Row) -> DiaryEntry? {
        guard let id = row.text("id"), let kind = row.text("kind").flatMap(DiaryEntry.Kind.init), let day = row.text("day") else { return nil }
        var anchor: RecordAnchor?
        if let record = row.text("record_id"), let start = row.double("start_ts") {
            let place = row.double("lat").flatMap { lat in row.double("lon").map { Coordinate(lat, $0) } }
            anchor = RecordAnchor(recordID: record, start: Date(timeIntervalSince1970: start),
                            end: row.double("end_ts").map { Date(timeIntervalSince1970: $0) }, coordinate: place,
                            placeID: row.text("place_id"), label: row.text("label") ?? "")
        }
        return DiaryEntry(id: id, kind: kind, day: DayKey(day), title: row.text("title") ?? "", body: row.text("body") ?? "", anchor: anchor)
    }

    /// Saves an entry, or removes it when there is nothing left in it.
    public func save(_ entry: DiaryEntry, now: Date = Date()) throws {
        if entry.isBlank { return try delete(entry.id) }
        let anchor = entry.anchor, stamp = now.timeIntervalSince1970
        try db.query("""
            INSERT INTO entries (id, kind, day, title, body, record_id, start_ts, end_ts, lat, lon, place_id, label, created_at, updated_at)
            VALUES (?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?)
            ON CONFLICT(id) DO UPDATE SET day = excluded.day, title = excluded.title, body = excluded.body,
                record_id = excluded.record_id, start_ts = excluded.start_ts, end_ts = excluded.end_ts, lat = excluded.lat,
                lon = excluded.lon, place_id = excluded.place_id, label = excluded.label, updated_at = excluded.updated_at
            """, [entry.id, entry.kind.rawValue, entry.day.text, entry.title, entry.body, anchor?.recordID,
                  anchor?.start.timeIntervalSince1970, anchor?.end?.timeIntervalSince1970, anchor?.coordinate?.latitude,
                  anchor?.coordinate?.longitude, anchor?.placeID, anchor?.label, stamp, stamp])
    }

    public func delete(_ id: String) throws { try db.query("DELETE FROM entries WHERE id = ?", [id]) }

    /// Every day something was written on, for the contents page.
    public func summaries() throws -> [DayKey: DaySummary] {
        var found: [DayKey: DaySummary] = [:]
        for row in try db.query("SELECT day, kind, title FROM entries") {
            guard let day = row.text("day") else { continue }
            var summary = found[DayKey(day)] ?? DaySummary()
            summary.hasWriting = true
            if row.text("kind") == DiaryEntry.Kind.day.rawValue { summary.title = row.text("title") ?? "" }
            found[DayKey(day)] = summary
        }
        return found
    }

    // MARK: Photos

    public func hiddenPhotos() throws -> Set<String> { Set(try db.query("SELECT asset_id FROM hidden_photos").compactMap { $0.text("asset_id") }) }

    public func setPhoto(_ id: String, hidden: Bool, now: Date = Date()) throws {
        if hidden {
            try db.query("INSERT OR REPLACE INTO hidden_photos (asset_id, hidden_at) VALUES (?, ?)", [id, now.timeIntervalSince1970])
        } else {
            try db.query("DELETE FROM hidden_photos WHERE asset_id = ?", [id])
        }
    }

    /// Writes a complete copy, for the person to keep somewhere safe.
    public func backup(to url: URL) throws {
        if FileManager.default.fileExists(atPath: url.path) { try FileManager.default.removeItem(at: url) }
        try db.query("VACUUM INTO ?", [url.path])
    }
}
