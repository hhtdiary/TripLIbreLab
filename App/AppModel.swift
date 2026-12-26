import LabCore
import SwiftUI

@MainActor @Observable
final class AppModel {
    enum Section { case day, contents }
    enum State { case loading, welcome, open }

    private(set) var state = State.loading
    var section = Section.day
    var problem: String?
    private(set) var isImporting = false

    // The opened diary
    private(set) var travel: TravelFile?
    private(set) var isSample = false
    private(set) var pages: [DayKey] = []
    private(set) var summaries: [DayKey: DiaryStore.DaySummary] = [:]
    private var store: DiaryStore?

    // The open page
    private(set) var day: DiaryDay?
    private(set) var tracks: [String: TripTrack] = [:]
    private(set) var dayEntry: DiaryEntry?
    private(set) var stopNotes: [String: DiaryEntry] = [:]
    private(set) var looseNotes: [DiaryEntry] = []
    private(set) var answers: [String: WhatIfAnswer] = [:]
    private var answerEntries: [String: DiaryEntry] = [:]

    // Photos
    let library = PhotoLibrary()
    private(set) var access = PhotoLibrary.Access.notAsked
    private(set) var photos: [PlacedPhoto] = []
    private(set) var hiddenCount = 0

    // Replay
    var selectedTrip: String?
    var whatIfTrip: String?
    var showsWholeDay = false
    private(set) var time = Date.distantPast
    private(set) var isPlaying = false
    private var playback: Task<Void, Never>?

    // MARK: Files

    private struct Handoff: @unchecked Sendable { let file: TravelFile }   // opened on one thread, then used only on the main one

    private static var folder: URL { URL.applicationSupportDirectory.appendingPathComponent("Diary", isDirectory: true) }
    private static var travelURL: URL { folder.appendingPathComponent("travel.sqlite") }
    private static func diaryURL(sample: Bool) -> URL { folder.appendingPathComponent(sample ? "diary-sample.sqlite" : "diary.sqlite") }

    private nonisolated static func open(_ url: URL) async throws -> Handoff {
        try await Task.detached(priority: .userInitiated) { Handoff(file: try TravelFile(url)) }.value
    }

    func start() async {
        guard state == .loading else { return }
        do {
            // Readable only while the device is unlocked, except by a write that is already under way.
            try FileManager.default.createDirectory(at: Self.folder, withIntermediateDirectories: true,
                                                    attributes: [.protectionKey: FileProtectionType.completeUnlessOpen])
        } catch { problem = error.localizedDescription }
        #if DEBUG
        if ProcessInfo.processInfo.arguments.contains("--fresh") { try? FileManager.default.removeItem(at: Self.diaryURL(sample: true)) }
        if ProcessInfo.processInfo.arguments.contains("--sample") { return await openSample() }
        #endif
        guard FileManager.default.fileExists(atPath: Self.travelURL.path) else { state = .welcome; return }
        do { try show(await Self.open(Self.travelURL).file, sample: false) } catch {
            problem = error.localizedDescription
            state = .welcome
        }
    }

    func openSample() async {
        guard let url = Bundle.main.url(forResource: "travel-sample", withExtension: "sqlite") else { return }
        do { try show(await Self.open(url).file, sample: true) } catch { problem = error.localizedDescription }
    }

    /// Copies the chosen export in, checks it, and only then replaces the one before it.
    func importFile(_ url: URL) async {
        isImporting = true
        defer { isImporting = false }
        let incoming = Self.folder.appendingPathComponent("incoming.sqlite")
        do {
            let next = try await Task.detached(priority: .userInitiated) { () -> Handoff in
                let scoped = url.startAccessingSecurityScopedResource()
                defer { if scoped { url.stopAccessingSecurityScopedResource() } }
                let files = FileManager.default
                try? files.removeItem(at: incoming)
                try files.copyItem(at: url, to: incoming)
                return Handoff(file: try TravelFile(incoming))
            }.value
            guard !next.file.trips.isEmpty else { throw ImportError.noTrips }
            if !isSample { closePage() }
            travel = nil
            if FileManager.default.fileExists(atPath: Self.travelURL.path) {
                _ = try FileManager.default.replaceItemAt(Self.travelURL, withItemAt: incoming)
            } else {
                try FileManager.default.moveItem(at: incoming, to: Self.travelURL)
            }
            var kept = Self.travelURL   // can be exported from TripLibre again, so it needn't fill the device backup
            var values = URLResourceValues()
            values.isExcludedFromBackup = true
            try? kept.setResourceValues(values)
            try show(await Self.open(Self.travelURL).file, sample: false)
        } catch {
            try? FileManager.default.removeItem(at: incoming)
            problem = error.localizedDescription
            if travel == nil { state = .loading; await start() }
        }
    }

    enum ImportError: LocalizedError {
        case noTrips
        var errorDescription: String? { "This diary contains no recorded trips yet." }
    }

    func leaveSample() async {
        closePage()
        travel = nil
        store = nil
        isSample = false
        section = .day
        state = .loading
        await start()
    }

    private func closePage() {
        pause()
        day = nil
        tracks = [:]
        photos = []
    }

    private func show(_ file: TravelFile, sample: Bool) throws {
        store = try DiaryStore(Self.diaryURL(sample: sample))
        travel = file
        isSample = sample
        reloadContents()
        section = .day
        if let last = file.days.last ?? pages.last { turn(to: last) }
        state = .open
    }

    private func reloadContents() {
        summaries = attempt { try store?.summaries() } ?? [:]
        pages = Set(travel?.days ?? []).union(summaries.keys).sorted()
    }

    /// A copy of everything written, to keep or move elsewhere.
    func diaryCopy() -> URL? {
        let url = FileManager.default.temporaryDirectory.appendingPathComponent("TripLibreLab diary.sqlite")
        return attempt { try store?.backup(to: url) } == nil ? nil : url
    }

    private func attempt<T>(_ work: () throws -> T?) -> T? {
        do { return try work() } catch {
            problem = "Your diary could not be saved or read. \(error.localizedDescription)"
            return nil
        }
    }

    // MARK: Pages

    func turn(to key: DayKey) {
        guard let travel else { return }
        pause()
        let next = travel.day(key)
        day = next
        tracks = Dictionary(next.trips.map { ($0.id, TripTrack($0, points: travel.trackPoints(during: $0))) }, uniquingKeysWith: { first, _ in first })
        selectedTrip = next.trips.first?.id
        whatIfTrip = nil
        time = next.trips.first?.departure ?? key.start(in: next.timeZone)
        section = .day
        loadWriting(next)
        refreshPhotos()
    }

    func neighbour(_ step: Int) -> DayKey? {
        guard let key = day?.key, let index = pages.firstIndex(of: key), pages.indices.contains(index + step) else { return nil }
        return pages[index + step]
    }

    private func loadWriting(_ day: DiaryDay) {
        dayEntry = attempt { try store?.entries(.day, day: day.key).first }
        let span = day.trips.first.flatMap { first in day.trips.last.map { DateInterval(start: first.departure, end: max($0.arrival, first.departure).addingTimeInterval(1)) } }
        func link(_ kind: DiaryEntry.Kind, _ records: [RecordAnchor]) -> (linked: [String: DiaryEntry], loose: [DiaryEntry]) {
            let found = attempt { try store?.entries(kind, day: day.key, span: span) } ?? []
            var result = EntryLinker.link(found, to: records)
            for record in records {   // remember a new ID or date, so the note is found directly next time
                guard var entry = result.linked[record.recordID], entry.anchor?.recordID != record.recordID || entry.day != day.key else { continue }
                entry.anchor = record
                entry.day = day.key
                _ = attempt { try store?.save(entry) }
                result.linked[record.recordID] = entry
            }
            return (result.linked, result.loose.filter { $0.day == day.key })
        }
        let stops = link(.stop, day.trips.map { RecordAnchor($0.destination) })
        stopNotes = stops.linked
        looseNotes = stops.loose
        answerEntries = link(.whatIf, day.trips.map { RecordAnchor($0) }).linked
        answers = answerEntries.compactMapValues { WhatIfAnswer(json: $0.body) }
    }

    // MARK: Writing. Every change is saved at once, so there is no Save button and nothing to lose.

    func write(title: String? = nil, text: String? = nil) {
        guard let key = day?.key else { return }
        var entry = dayEntry ?? DiaryEntry(kind: .day, day: key)
        if let title { entry.title = title }
        if let text { entry.body = text }
        guard entry != dayEntry else { return }
        dayEntry = entry
        _ = attempt { try store?.save(entry) }
        reloadContents()
    }

    func write(_ text: String, about stop: Stop) {
        guard let key = day?.key else { return }
        var entry = stopNotes[stop.id] ?? DiaryEntry(kind: .stop, day: key)
        guard entry.body != text else { return }
        entry.body = text
        entry.anchor = RecordAnchor(stop)
        stopNotes[stop.id] = entry
        _ = attempt { try store?.save(entry) }
        reloadContents()
    }

    func answer(_ answer: WhatIfAnswer, for trip: Trip) {
        guard let key = day?.key else { return }
        var entry = answerEntries[trip.id] ?? DiaryEntry(kind: .whatIf, day: key)
        entry.body = answer.json
        entry.anchor = RecordAnchor(trip)
        answerEntries[trip.id] = entry
        answers[trip.id] = answer
        _ = attempt { try store?.save(entry) }
        reloadContents()
    }

    func answerText(for trip: Trip) -> String? {
        let text = answers[trip.id]?.summary { trip.clock($0) } ?? ""
        return text.isEmpty ? nil : "I would \(text)"
    }

    // MARK: Photos

    func askForPhotos() async {
        await library.ask()
        refreshPhotos()
    }

    func refreshPhotos() {
        access = library.access
        guard let day else { return }
        let hidden = attempt { try store?.hiddenPhotos() } ?? []
        let found = library.photos(in: day.photoWindow)
        hiddenCount = found.filter { hidden.contains($0.id) }.count
        photos = PhotoMatcher.place(found.filter { !hidden.contains($0.id) }, in: day, tracks: tracks)
    }

    func hide(_ photo: PlacedPhoto) {
        _ = attempt { try store?.setPhoto(photo.id, hidden: true) }
        refreshPhotos()
    }

    func showHiddenPhotos() {
        guard let day else { return }
        for photo in library.photos(in: day.photoWindow) { _ = attempt { try store?.setPhoto(photo.id, hidden: false) } }
        refreshPhotos()
    }

    func caption(_ photo: PlacedPhoto) -> String {
        switch photo.spot {
        case .stop(let id): day?.stops.first { $0.id == id }?.name ?? "That day"
        case .trip(let id): day?.trips.first { $0.id == id }.map { "To \($0.destination.name)" } ?? "On the way"
        case .day: "That day"
        }
    }

    func jump(to photo: PlacedPhoto) {
        guard let day else { return }
        let trip = switch photo.spot {
        case .trip(let id): day.trips.first { $0.id == id }
        case .stop(let id): day.trips.first { $0.destination.id == id } ?? day.trips.first
        case .day: day.trips.last { $0.departure <= photo.photo.taken } ?? day.trips.first
        }
        select(trip, at: photo.photo.taken)
    }

    // MARK: Replay

    var replayRange: ClosedRange<Date>? {
        guard let first = day?.trips.first, let last = day?.trips.map(\.arrival).max() else { return nil }
        return first.departure.addingTimeInterval(-15 * 60)...max(last, first.departure).addingTimeInterval(60)
    }

    var movingTrip: Trip? { day?.trips.first { time >= $0.departure && time < $0.arrival } }
    private var arrivedTrip: Trip? { day?.trips.last { $0.arrival <= time } }
    var place: String { movingTrip.map { "\($0.origin.name) to \($0.destination.name)" } ?? "At \(arrivedTrip?.destination.name ?? day?.trips.first?.origin.name ?? "")" }

    var position: Coordinate? {
        if let trip = movingTrip { return tracks[trip.id]?.position(at: time) }
        if let trip = arrivedTrip { return tracks[trip.id]?.coordinates.last ?? trip.destination.coordinate }
        return day?.trips.first.flatMap { tracks[$0.id]?.coordinates.first ?? $0.origin.coordinate }
    }

    func select(_ trip: Trip?, at moment: Date? = nil) {
        guard let trip, let range = replayRange else { return }
        pause()
        selectedTrip = trip.id
        if whatIfTrip != nil { whatIfTrip = trip.id }
        time = min(max(moment ?? trip.departure, range.lowerBound), range.upperBound)
    }

    func scrub(to moment: Date) {
        pause()
        time = moment
        if let trip = movingTrip { selectedTrip = trip.id }
    }

    func pause() {
        playback?.cancel()
        playback = nil
        isPlaying = false
    }

    /// Plays trips slowly and skips quickly through stays. With Reduce Motion it steps from one event to the next.
    func play(inSteps: Bool) {
        guard let range = replayRange else { return }
        pause()
        if time >= range.upperBound.addingTimeInterval(-60) { time = range.lowerBound }
        isPlaying = true
        playback = Task { [weak self] in
            while !Task.isCancelled {
                try? await Task.sleep(for: inSteps ? .seconds(1.5) : .milliseconds(33))
                guard !Task.isCancelled, let self, self.tick(inSteps: inSteps, until: range.upperBound) else { return }
            }
        }
    }

    private func tick(inSteps: Bool, until end: Date) -> Bool {
        let moving = movingTrip
        let next = moving?.arrival ?? day?.trips.first { $0.departure > time }?.departure ?? end
        time = min(next, inSteps ? next : time.addingTimeInterval(moving == nil ? 400 : 20))
        if let trip = movingTrip { selectedTrip = trip.id }
        guard time < end else { pause(); return false }
        return true
    }
}

extension Trip {
    func clock(_ shiftMinutes: Int = 0) -> String { Clock.text(departure.addingTimeInterval(Double(shiftMinutes) * 60), timeZone) }
}

enum Clock {
    static func text(_ date: Date, _ zone: TimeZone) -> String {
        var style = Date.FormatStyle(date: .omitted, time: .shortened)
        style.timeZone = zone
        return date.formatted(style)
    }

    static func date(_ key: DayKey, _ template: Date.FormatStyle) -> String {
        var style = template
        style.timeZone = .gmt
        return key.start(in: .gmt).formatted(style)
    }

    static func length(_ seconds: TimeInterval) -> String {
        let minutes = Int((seconds / 60).rounded())
        return minutes < 60 ? "\(minutes) min" : "\(minutes / 60) h \(String(format: "%02d", minutes % 60))"
    }
}
