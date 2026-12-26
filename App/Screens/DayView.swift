import LabCore
import SwiftUI

/// One day: the record and the diary. Side by side on an open spread, one after the other on a single page.
struct DayView: View {
    @Environment(AppModel.self) private var model
    let isSpread: Bool

    private static let outer: CGFloat = 26
    private static let inner: CGFloat = 48

    var body: some View {
        Group {
            if let day = model.day {
                if isSpread { spread(day) } else { page(day) }
            } else {
                Text("Choose a day from Contents.").font(.print)
            }
        }
    }

    private func page(_ day: DiaryDay) -> some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 0) {
                DayHeader(day: day).padding(.horizontal, 16)
                if !day.trips.isEmpty {
                    RouteMap().frame(height: 230).padding(EdgeInsets(top: 4, leading: 16, bottom: 6, trailing: 16))
                    ReplayBar().padding(.horizontal, 16)
                }
                Rule(isHeavy: true)
                DayWriting(minimumLines: 3).padding(EdgeInsets(top: 8, leading: 16, bottom: 6, trailing: 16))
                Rule(isHeavy: true)
                ForEach(day.trips) { trip in
                    VStack(alignment: .leading, spacing: 0) {
                        TripLine(trip: trip)
                        StopLine(trip: trip, isSelected: isSelected(trip), showsName: false)
                            .padding(.leading, 74)
                        Rule()
                    }
                    .padding(.horizontal, 16)
                    .background(isSelected(trip) ? Ink.marker : .clear)
                }
                LooseNotes().padding(16)
            }
            .padding(.bottom, 24)
        }
        .scrollDismissesKeyboard(.interactively)
    }

    private func spread(_ day: DiaryDay) -> some View {
        ZStack(alignment: .trailing) {
            ScrollView {
                VStack(spacing: 0) {
                    HStack(alignment: .top, spacing: 0) {
                        VStack(alignment: .leading, spacing: 0) {
                            DayHeader(day: day)
                            if !day.trips.isEmpty {
                                RouteMap().frame(minHeight: 260, maxHeight: .infinity).padding(.vertical, 6)
                                ReplayBar()
                            }
                            Spacer(minLength: 0)
                            Rule(isHeavy: true)
                        }
                        .modifier(LeftHalf())
                        VStack(alignment: .leading, spacing: 0) {
                            DayWriting(minimumLines: 5)
                            Spacer(minLength: 6)
                            Rule(isHeavy: true)
                        }
                        .modifier(RightHalf())
                    }
                    .fixedSize(horizontal: false, vertical: true)
                    // One row for both pages, so each line stays level with the trip that led there.
                    ForEach(day.trips) { trip in
                        HStack(spacing: 0) {
                            VStack(spacing: 0) {
                                TripLine(trip: trip).frame(maxHeight: .infinity)
                                Rule()
                            }
                            .background(isSelected(trip) ? Ink.marker : .clear)
                            .modifier(LeftHalf())
                            VStack(spacing: 0) {
                                StopLine(trip: trip, isSelected: isSelected(trip), showsName: true).frame(maxHeight: .infinity)
                                Rule()
                            }
                            .background(isSelected(trip) ? Ink.marker : .clear)
                            .modifier(RightHalf())
                        }
                        .fixedSize(horizontal: false, vertical: true)
                    }
                    HStack(alignment: .top, spacing: 0) {
                        Color.clear.frame(height: 1).modifier(LeftHalf())
                        LooseNotes().padding(.top, 12).modifier(RightHalf())
                    }
                }
                .padding(.vertical, 18)
            }
            .scrollDismissesKeyboard(.interactively)
            if let trip = day.trips.first(where: { $0.id == model.whatIfTrip }) {
                GeometryReader { area in
                    WhatIfView(trip: trip, isSpread: true)
                        .padding(EdgeInsets(top: 18, leading: Self.inner, bottom: 0, trailing: Self.outer))
                        .frame(width: area.size.width / 2)
                        .background(GraphPaper())
                        .frame(maxWidth: .infinity, alignment: .trailing)
                }
                .transition(.opacity)
            }
        }
    }

    private func isSelected(_ trip: Trip) -> Bool { trip.id == model.selectedTrip }

    private struct LeftHalf: ViewModifier {
        func body(content: Content) -> some View {
            content.frame(maxWidth: .infinity, alignment: .leading).padding(.leading, outer).padding(.trailing, inner)
        }
    }
    private struct RightHalf: ViewModifier {
        func body(content: Content) -> some View {
            content.frame(maxWidth: .infinity, alignment: .leading).padding(.leading, inner).padding(.trailing, outer)
        }
    }
}

private struct DayHeader: View {
    @Environment(AppModel.self) private var model
    let day: DiaryDay

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            HStack(spacing: 0) {
                Text(Clock.date(day.key, .dateTime.weekday(.wide).day().month(.abbreviated)))
                    .font(.pageTitle).minimumScaleFactor(0.7).accessibilityAddTraits(.isHeader)
                Spacer(minLength: 8)
                turnButton("Earlier day", "chevron.left", model.neighbour(-1))
                turnButton("Later day", "chevron.right", model.neighbour(1))
            }
            HStack {
                Text(subtitle).font(.print).foregroundStyle(Ink.soft)
                Spacer(minLength: 8)
                if day.trips.count > 1 {
                    Button(model.showsWholeDay ? "This trip" : "Whole day") { model.showsWholeDay.toggle() }.buttonStyle(LinkStyle())
                }
            }
        }
    }

    private var subtitle: String {
        let count = day.trips.isEmpty ? "No recorded trips" : day.trips.count == 1 ? "1 trip" : "\(day.trips.count) trips"
        return model.isSample ? count + ", sample day" : count
    }

    @ViewBuilder private func turnButton(_ label: LocalizedStringKey, _ icon: String, _ key: DayKey?) -> some View {
        if model.pages.count > 1 {
            Button { if let key { model.turn(to: key) } } label: { Image(systemName: icon).fontWeight(.semibold).frame(width: 44, height: 44).contentShape(Rectangle()) }
                .buttonStyle(.plain)
                .opacity(key == nil ? 0.3 : 1)
                .disabled(key == nil)
                .accessibilityLabel(label)
        }
    }
}

private struct ReplayBar: View {
    @Environment(AppModel.self) private var model
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        VStack(alignment: .leading, spacing: 2) {
            Text(caption).font(.note).foregroundStyle(Ink.soft)
            HStack(spacing: 14) {
                Button { if model.isPlaying { model.pause() } else { model.play(inSteps: reduceMotion) } } label: {
                    Image(systemName: model.isPlaying ? "pause.fill" : "play.fill").font(.title3)
                        .frame(width: 50, height: 50).background(Ink.paper, in: Circle()).overlay { Circle().stroke(Ink.main, lineWidth: 2.5) }
                }
                .buttonStyle(.plain)
                .accessibilityLabel(model.isPlaying ? "Pause" : "Play the day")
                if let range = model.replayRange {
                    VStack(spacing: 0) {
                        HStack {
                            Text(model.place).lineLimit(1)
                            Spacer(minLength: 8)
                            Text(clock).monospacedDigit()
                        }
                        .font(.system(.body, design: .serif, weight: .semibold))
                        TripMarks(range: range).frame(height: 8)
                        Slider(value: Binding(get: { model.time.timeIntervalSince1970 }, set: { model.scrub(to: Date(timeIntervalSince1970: $0)) }),
                               in: range.lowerBound.timeIntervalSince1970...range.upperBound.timeIntervalSince1970)
                            .tint(Ink.dot)
                            .accessibilityLabel("Time of day")
                            .accessibilityValue("\(clock), \(model.place)")
                    }
                }
            }
        }
        .padding(.bottom, 6)
    }

    private var caption: String { model.selectedTrip.flatMap { model.tracks[$0]?.caption } ?? "" }
    private var clock: String {
        let zone = model.day?.trips.last { $0.departure <= model.time }?.timeZone ?? model.day?.timeZone ?? .current
        return Clock.text(model.time, zone)
    }
}

/// Where in the day the trips are.
private struct TripMarks: View {
    @Environment(AppModel.self) private var model
    let range: ClosedRange<Date>

    var body: some View {
        Canvas { context, size in
            let span = range.upperBound.timeIntervalSince(range.lowerBound)
            context.fill(Path(CGRect(x: 0, y: size.height / 2 - 0.75, width: size.width, height: 1.5)), with: .color(Ink.rule))
            for trip in model.day?.trips ?? [] {
                let x = trip.departure.timeIntervalSince(range.lowerBound) / span * size.width
                let width = max(4, trip.arrival.timeIntervalSince(trip.departure) / span * size.width)
                context.fill(Path(CGRect(x: x, y: 0, width: width, height: size.height)), with: .color(Ink.pen))
            }
        }
        .accessibilityHidden(true)
    }
}

private struct DayWriting: View {
    @Environment(AppModel.self) private var model
    let minimumLines: Int

    var body: some View {
        VStack(alignment: .leading, spacing: 2) {
            TextField("Name for this day", text: Binding(get: { model.dayEntry?.title ?? "" }, set: { model.write(title: $0) }),
                      prompt: Text("Name this day").foregroundStyle(Ink.soft))
                .font(.hand(30, .title)).frame(minHeight: 44).submitLabel(.done).accessibilityIdentifier("day-title")
            HandText(label: "Diary for this day", prompt: "What do you want to remember?", minimumLines: minimumLines, isRuled: true, identifier: "day-text",
                     text: Binding(get: { model.dayEntry?.body ?? "" }, set: { model.write(text: $0) }))
            PhotoStrip()
        }
    }
}

private struct TripLine: View {
    @Environment(AppModel.self) private var model
    let trip: Trip

    var body: some View {
        let isSelected = model.selectedTrip == trip.id, answer = model.answerText(for: trip)
        HStack(spacing: 6) {
            Button { model.select(trip) } label: {
                HStack(spacing: 0) {
                    Text(trip.clock()).font(.small).foregroundStyle(Ink.soft).frame(width: 70, alignment: .leading)
                    Rectangle().fill(Ink.margin).frame(width: 1.5).padding(.vertical, 2)
                    VStack(alignment: .leading, spacing: 0) {
                        Text("\(trip.origin.name) to \(trip.destination.name)").font(.system(.body, design: .serif, weight: .semibold))
                        Text("\(trip.modeText), \(trip.length)").font(.small).foregroundStyle(Ink.soft)
                    }
                    .padding(.leading, 10)
                    Spacer(minLength: 0)
                }
                .frame(minHeight: 50)
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .accessibilityElement(children: .combine)
            .accessibilityAddTraits(isSelected ? [.isButton, .isSelected] : .isButton)
            if isSelected || answer != nil {
                Button { model.select(trip); model.whatIfTrip = trip.id } label: {
                    Text(answer ?? "What if?").font(.hand(18)).underline(answer == nil).foregroundStyle(Ink.red)
                        .multilineTextAlignment(.trailing).lineLimit(3).frame(maxWidth: 150, minHeight: 44, alignment: .trailing).contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .fixedSize(horizontal: true, vertical: false)
                .accessibilityLabel(answer.map { "Hypothetical: \($0)" } ?? "What if, \(trip.origin.name) to \(trip.destination.name)")
            }
        }
    }
}

private struct StopLine: View {
    @Environment(AppModel.self) private var model
    let trip: Trip
    let isSelected: Bool
    let showsName: Bool
    private var stop: Stop { trip.destination }

    var body: some View {
        HStack(spacing: 10) {
            if showsName {
                VStack(alignment: .leading, spacing: 0) {
                    Text(stop.name).font(.system(.body, design: .serif, weight: .semibold)).lineLimit(2)
                    Text(stay).font(.small).foregroundStyle(Ink.soft)
                }
                .frame(width: 160, alignment: .leading)
            }
            HandText(label: "Note about \(stop.name), \(stay)", prompt: isSelected ? "Write about \(stop.name)" : showsName ? "" : "At \(stop.name)",
                     onFocus: { if !isSelected || model.isPlaying { model.select(trip, at: trip.arrival) } },
                     text: Binding(get: { model.stopNotes[stop.id]?.body ?? "" }, set: { model.write($0, about: stop) }))
        }
        .frame(minHeight: showsName ? 50 : 44)
    }

    private var stay: String {
        stop.departure.map { Clock.length($0.timeIntervalSince(stop.arrival)) } ?? "from \(Clock.text(stop.arrival, trip.timeZone))"
    }
}

/// Notes whose stop is no longer in the record. Kept, readable, never dropped.
private struct LooseNotes: View {
    @Environment(AppModel.self) private var model

    var body: some View {
        if !model.looseNotes.isEmpty {
            VStack(alignment: .leading, spacing: 6) {
                Text("Loose notes").font(.question).accessibilityAddTraits(.isHeader)
                Text("TripLibre no longer has these stops, so the notes are kept here.").font(.note).foregroundStyle(Ink.soft)
                ForEach(model.looseNotes) { note in
                    VStack(alignment: .leading, spacing: 0) {
                        Text(note.anchor?.label ?? "").font(.small).foregroundStyle(Ink.soft)
                        Text(note.body).font(.hand(20)).textSelection(.enabled)
                    }
                    .accessibilityElement(children: .combine)
                }
            }
        }
    }
}
