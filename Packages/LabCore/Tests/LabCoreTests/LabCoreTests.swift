import SQLite3
import XCTest
@testable import LabCore

final class TravelFileTests: XCTestCase {
    static let fixtures = URL(fileURLWithPath: #filePath).deletingLastPathComponent()
        .appendingPathComponent("../../../../fixtures").standardizedFileURL

    static func open(_ name: String) throws -> TravelFile { try TravelFile(fixtures.appendingPathComponent(name)) }
    static func sampleDay() throws -> (TravelFile, DiaryDay) {
        let file = try open("travel-sample.sqlite")
        return (file, file.day(DayKey("2026-09-15")))
    }

    func testSampleDay() throws {
        let (file, day) = try Self.sampleDay()
        XCTAssertEqual(file.days, [DayKey("2026-09-15")])
        XCTAssertEqual(day.trips.map(\.minutes), [27, 12, 13, 35, 20, 35], "the soft-deleted trip must not appear")
        XCTAssertEqual(day.stops.map(\.name), ["Home", "Penn", "Lunch spot", "Penn", "Grocery", "Home", "Friend or family"])
        XCTAssertEqual(day.trips[0].modeText, "Bike", "the user's correction wins over the automatic mode")
        XCTAssertEqual(day.trips[3].modeText, "Walk, subway, walk")
        XCTAssertNil(day.trips[5].destination.departure, "still there at export time")
        XCTAssertFalse(file.isNewerThanChecked)
    }

    func testFidelityMatchesTheContract() throws {
        let (file, day) = try Self.sampleDay()
        let tracks = day.trips.map { TripTrack($0, points: file.trackPoints(during: $0)) }
        XCTAssertEqual(tracks.map(\.fidelity), [.measured, .measured, .shape, .measured, .schematic, .measured])
        XCTAssertEqual(tracks[4].lines.map(\.isGuess), [true])
        XCTAssertEqual(tracks[5].lines.map(\.isGuess), [false, true, false], "the silent stretch is dotted")
        for (trip, track) in zip(day.trips, tracks) {
            for minute in 0...trip.minutes { XCTAssertNotNil(track.position(at: trip.departure.addingTimeInterval(Double(minute) * 60))) }
        }
    }

    /// A flight with one long straight leg in its simplified route. Found in a real export.
    func testALongLegIsOnlyAGapWhereTheFixesStop() throws {
        let sample = try Self.sampleDay().1.trips[5]
        let route = [0, 0.001, 0.002, 0.003, 0.004, 0.2, 0.201, 0.202, 0.203].map { Coordinate(40, -75 + $0) }
        func encode(_ path: [Coordinate]) -> String {
            var text = "", last = (0, 0)
            for place in path {
                let now = (Int((place.latitude * 1e5).rounded()), Int((place.longitude * 1e5).rounded()))
                for delta in [now.0 - last.0, now.1 - last.1] {
                    var value = delta < 0 ? ~(delta << 1) : delta << 1
                    while value >= 0x20 { text.unicodeScalars.append(UnicodeScalar(UInt8((value & 0x1f) | 0x20) + 63)); value >>= 5 }
                    text.unicodeScalars.append(UnicodeScalar(UInt8(value) + 63))
                }
                last = now
            }
            return text
        }
        let trip = Trip(id: "flight", departure: sample.departure, arrival: sample.arrival, timeZone: sample.timeZone, origin: sample.origin,
                        destination: sample.destination, modes: ["flight"], distance: nil, encodedRoute: encode(route), hasGap: true)
        func fixes(_ range: [Double]) -> [TrackPoint] {
            range.enumerated().map { TrackPoint(time: trip.departure.addingTimeInterval(Double($0.offset + 1)), coordinate: Coordinate(40, -75 + $0.element)) }
        }
        let everywhere = Array(stride(from: 0, through: 0.203, by: 0.001))
        XCTAssertEqual(TripTrack(trip, points: fixes(everywhere)).lines.map(\.isGuess), [false])
        XCTAssertEqual(TripTrack(trip, points: fixes(everywhere.filter { $0 < 0.05 || $0 > 0.15 })).lines.map(\.isGuess), [false, true, false])
        XCTAssertEqual(TripTrack(trip, points: []).lines.map(\.isGuess), [false, true, false])
    }

    func testMissingGPSOldAndNewerFiles() throws {
        let bare = try Self.open("travel-no-gps.sqlite")
        let day = bare.day(bare.days[0])
        XCTAssertTrue(day.trips.allSatisfy { TripTrack($0, points: bare.trackPoints(during: $0)).fidelity == .schematic })
        XCTAssertEqual(try Self.open("travel-v1.sqlite").schemaVersion, 1)
        XCTAssertTrue(try Self.open("travel-future-schema.sqlite").isNewerThanChecked)
        XCTAssertTrue(try Self.open("travel-empty.sqlite").trips.isEmpty)
    }

    func testRefusals() {
        XCTAssertThrowsError(try Self.open("not-sqlite.sqlite")) { XCTAssertEqual($0 as? TravelFileError, .notSQLite) }
        XCTAssertThrowsError(try Self.open("not-triplibre.sqlite")) { XCTAssertEqual($0 as? TravelFileError, .notTripLibre) }
    }

    func testDeletedPlacesStayGone() throws {
        let copy = FileManager.default.temporaryDirectory.appendingPathComponent("\(UUID().uuidString).sqlite")
        defer { try? FileManager.default.removeItem(at: copy) }
        try FileManager.default.copyItem(at: Self.fixtures.appendingPathComponent("travel-sample.sqlite"), to: copy)
        let trip = try Self.sampleDay().1.trips[3], place = try XCTUnwrap(trip.destination.placeID)
        XCTAssertEqual(trip.destination.name, "Grocery")
        do {   // what TripLibre leaves behind: the trip still points at a place whose visits are deleted too
            let db = try SQLiteConnection.readWrite(copy)
            try db.query("UPDATE places SET deleted = 1 WHERE id = ?", [place])
            try db.query("UPDATE visits SET deleted = 1 WHERE place_id = ?", [place])
            try db.query("UPDATE trips SET destination_place_id = ?, route_polyline = NULL WHERE id = ?", [place, trip.id])
        }
        func destination() throws -> Stop? { try TravelFile(copy).trips.first { $0.id == trip.id }?.destination }
        let stop = try XCTUnwrap(destination())
        XCTAssertEqual(stop.name, "Unnamed place")
        XCTAssertNil(stop.placeID)
        XCTAssertNil(stop.coordinate)
        do {   // a duplicate that was merged into the deleted place must not bring a name back either
            let db = try SQLiteConnection.readWrite(copy)
            let other = try XCTUnwrap(Self.sampleDay().1.trips[0].destination.placeID)
            try db.query("UPDATE places SET merged_into = ? WHERE id = ?", [place, other])
            try db.query("UPDATE trips SET destination_place_id = ? WHERE id = ?", [other, trip.id])
        }
        XCTAssertEqual(try destination()?.name, "Unnamed place")
    }

    func testReadingLeavesTheFileUntouched() throws {
        let url = Self.fixtures.appendingPathComponent("travel-sample.sqlite")
        let before = try Data(contentsOf: url)
        let (file, day) = try Self.sampleDay()
        _ = day.trips.map { file.trackPoints(during: $0) }
        XCTAssertEqual(try Data(contentsOf: url), before)
    }

    func testDamagedPolylineDrawsNothing() {
        XCTAssertEqual(Polyline.decode("_p~iF~ps|U_ulLnnqC_mqNvxq`@").count, 3)
        XCTAssertTrue(Polyline.decode("_p~iF~ps|U_ulL").isEmpty)
        XCTAssertTrue(Polyline.decode("héllo").isEmpty)
    }
}

final class DiaryStoreTests: XCTestCase {
    private var folder = FileManager.default.temporaryDirectory

    override func setUpWithError() throws {
        folder = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
    }
    override func tearDownWithError() throws { try FileManager.default.removeItem(at: folder) }

    func testWritingSurvivesReopeningAndBackup() throws {
        let url = folder.appendingPathComponent("diary.sqlite"), day = DayKey("2026-09-15")
        let stop = try TravelFileTests.sampleDay().1.trips[1].destination
        let note = DiaryEntry(kind: .stop, day: day, body: "好吃，下次再来 😋", anchor: RecordAnchor(stop))
        try DiaryStore(url).save(DiaryEntry(kind: .day, day: day, title: "Rode in", body: "It's \"fine\"\nsecond line"))
        try DiaryStore(url).save(note)
        let copy = folder.appendingPathComponent("it's a copy.sqlite")
        try DiaryStore(url).backup(to: copy)
        for file in [url, copy] {
            let store = try DiaryStore(file)
            XCTAssertEqual(try store.entries(.stop, day: day), [note])
            XCTAssertEqual(try store.entries(.day, day: day).first?.body, "It's \"fine\"\nsecond line")
            XCTAssertEqual(try store.summaries()[day], .init(title: "Rode in", hasWriting: true))
        }
    }

    func testClearingAnEntryRemovesIt() throws {
        let store = try DiaryStore(folder.appendingPathComponent("diary.sqlite")), day = DayKey("2026-09-15")
        var entry = DiaryEntry(kind: .day, day: day, title: "x")
        try store.save(entry)
        entry.title = "  "
        try store.save(entry)
        XCTAssertTrue(try store.summaries().isEmpty)
    }

    func testNotesFollowARecordAcrossMidnight() throws {
        let store = try DiaryStore(folder.appendingPathComponent("diary.sqlite"))
        let before = DayKey("2026-09-15"), after = DayKey("2026-09-16")
        let midnight = Date(timeIntervalSince1970: 1_789_531_200)
        func anchor(_ id: String, _ from: Double, _ to: Double) -> RecordAnchor {
            RecordAnchor(recordID: id, start: midnight.addingTimeInterval(from * 60), end: midnight.addingTimeInterval(to * 60),
                         coordinate: Coordinate(40, -75), placeID: nil, label: id)
        }
        let note = DiaryEntry(kind: .whatIf, day: before, body: "x", anchor: anchor("trip", -2, 20))
        try store.save(note)
        // A newer export says the same trip left at 00:03. Another trip on the old day overlaps the old times.
        let moved = anchor("trip", 3, 20), other = anchor("other", -5, 15), existing: Set = ["trip", "other"]
        func open(_ record: RecordAnchor, _ day: DayKey) throws -> (linked: [String: DiaryEntry], loose: [DiaryEntry]) {
            try store.attach(.whatIf, to: [record], day: day, span: DateInterval(start: record.start, end: record.end ?? record.start), existing: existing)
        }
        let old = try open(other, before)
        XCTAssertTrue(old.linked.isEmpty, "the note must not jump to another trip while its own still exists")
        XCTAssertTrue(old.loose.isEmpty)
        XCTAssertEqual(try open(moved, after).linked["trip"]?.id, note.id)
        XCTAssertEqual(try store.entries(.whatIf, day: after).first?.anchor, moved, "saved under its new day")
        XCTAssertTrue(try store.entries(.whatIf, day: before).isEmpty)
    }

    func testHiddenPhotos() throws {
        let store = try DiaryStore(folder.appendingPathComponent("diary.sqlite"))
        try store.setPhoto("a", hidden: true)
        try store.setPhoto("a", hidden: true)
        XCTAssertEqual(try store.hiddenPhotos(), ["a"])
        try store.setPhoto("a", hidden: false)
        XCTAssertTrue(try store.hiddenPhotos().isEmpty)
    }
}

final class LinkingTests: XCTestCase {
    private func anchor(_ id: String, _ from: Double, _ to: Double?, _ lat: Double = 40, place: String? = nil) -> RecordAnchor {
        RecordAnchor(recordID: id, start: Date(timeIntervalSince1970: from * 60), end: to.map { Date(timeIntervalSince1970: $0 * 60) },
               coordinate: Coordinate(lat, -75), placeID: place, label: id)
    }
    private func note(_ anchor: RecordAnchor) -> DiaryEntry { DiaryEntry(id: "note-\(anchor.recordID)", kind: .stop, day: DayKey("2026-01-01"), body: "x", anchor: anchor) }

    func testNotesFollowRebuiltRecords() {
        let notes = [note(anchor("old-a", 0, 60)), note(anchor("same", 100, 160))]
        let result = EntryLinker.link(notes, to: [anchor("new-a", 5, 62, 40.001), anchor("same", 300, 400, 41)])
        XCTAssertEqual(result.linked["new-a"]?.id, "note-old-a")
        XCTAssertEqual(result.linked["same"]?.id, "note-same", "the same ID always wins")
        XCTAssertTrue(result.loose.isEmpty)
    }

    func testNotesWithoutAMatchAreKeptLoose() {
        let notes = [note(anchor("gone", 0, 60)), note(anchor("moved", 100, 160))]
        let result = EntryLinker.link(notes, to: [anchor("far", 0, 60, 41), anchor("later", 150, 210)])
        XCTAssertTrue(result.linked.isEmpty)
        XCTAssertEqual(result.loose.count, 2)
    }

    func testTwoNotesNeverShareAStop() {
        let result = EntryLinker.link([note(anchor("a", 0, 30)), note(anchor("b", 28, 60))], to: [anchor("merged", 0, 60)])
        XCTAssertEqual(result.linked.count, 1)
        XCTAssertEqual(result.loose.count, 1)
    }

    func testStillThereStay() {
        let result = EntryLinker.link([note(anchor("open", 0, nil))], to: [anchor("closed", 0, 600)])
        XCTAssertNotNil(result.linked["closed"])
    }

    func testPhotosFindTheirPlace() throws {
        let (file, day) = try TravelFileTests.sampleDay()
        let tracks = Dictionary(uniqueKeysWithValues: day.trips.map { ($0.id, TripTrack($0, points: file.trackPoints(during: $0))) })
        let start = day.key.start(in: day.timeZone)
        func photo(_ id: String, _ hour: Double, _ place: Coordinate? = nil) -> PhotoRef {
            PhotoRef(id: id, taken: start.addingTimeInterval(hour * 3600), coordinate: place)
        }
        let placed = PhotoMatcher.place([
            photo("home", 7), photo("ride", 8.2, Coordinate(39.9526, -75.18)), photo("lunch", 12.6, Coordinate(39.954, -75.201)),
            photo("sent by a friend", 12.7, Coordinate(48.85, 2.35)), photo("no location", 18.75), photo("late", 24.5),
            photo("off route", 8.3, Coordinate(40.1, -75.18)),
        ], in: day, tracks: tracks)
        let spots = Dictionary(uniqueKeysWithValues: placed.map { ($0.id, $0.spot) })
        XCTAssertEqual(spots["home"], .stop(day.stops[0].id))
        XCTAssertEqual(spots["ride"], .trip(day.trips[0].id))
        XCTAssertEqual(spots["lunch"], .stop(day.stops[2].id))
        XCTAssertEqual(spots["sent by a friend"], .day)
        XCTAssertEqual(spots["no location"], .stop(day.stops[4].id))
        XCTAssertEqual(spots["late"], .stop(day.stops[6].id))
        XCTAssertEqual(spots["off route"], .day)
        XCTAssertTrue(day.photoWindow.contains(start.addingTimeInterval(24.5 * 3600)))
        XCTAssertFalse(day.photoWindow.contains(start.addingTimeInterval(31 * 3600)))
    }

    func testWhatIf() throws {
        var answer = WhatIfAnswer()
        XCTAssertEqual(answer.json, "")
        answer[.asItWas].choice = .mode
        answer[.asItWas].way = .bike
        answer[.raining].choice = .stay
        XCTAssertEqual(answer.summary { "\($0)" }, "bike; if raining, not go")
        XCTAssertEqual(WhatIfAnswer(json: answer.json), answer)
        let trips = try TravelFileTests.sampleDay().1.trips
        XCTAssertEqual(Pace(.bike, from: trips)?.minutes(for: trips[3].distance ?? 0), 24)
        XCTAssertEqual(Pace(.walk, from: trips)?.tripCount, 2)
        XCTAssertNil(Pace(.drive, from: trips))
        let walk = trips[1]
        let jittery = Trip(id: "jitter", departure: walk.departure, arrival: walk.departure.addingTimeInterval(300), timeZone: walk.timeZone, origin: walk.origin,
                           destination: walk.destination, modes: ["walk"], distance: 1200, encodedRoute: walk.encodedRoute, hasGap: false)
        XCTAssertEqual(Pace(.walk, from: trips + [jittery]), Pace(.walk, from: trips), "14 km/h is not a walk")
    }

    func testDaylightSavingDay() throws {
        let zone = try XCTUnwrap(TimeZone(identifier: "America/New_York")), key = DayKey("2026-11-01")
        XCTAssertEqual(key.end(in: zone).timeIntervalSince(key.start(in: zone)), 25 * 3600)
        XCTAssertEqual(DayKey(key.end(in: zone).addingTimeInterval(-1), in: zone), key)
    }
}
