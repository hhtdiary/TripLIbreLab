import LabCore
import SwiftUI

/// The optional page: looking back, what would you do instead? Stated answers only; nothing here predicts anything.
struct WhatIfView: View {
    @Environment(AppModel.self) private var model
    let trip: Trip
    let isSpread: Bool
    @State private var condition = WhatIfAnswer.Condition.asItWas

    private var answer: WhatIfAnswer { model.answers[trip.id] ?? WhatIfAnswer() }
    private func change(_ edit: (inout WhatIfAnswer.Reply) -> Void) {
        var next = answer
        edit(&next[condition])
        model.answer(next, for: trip)
    }

    var body: some View {
        let reply = answer[condition], margin: CGFloat = isSpread ? 0 : 16
        VStack(alignment: .leading, spacing: 0) {
            HStack(alignment: .firstTextBaseline) {
                Text("What if?").font(.pageTitle).accessibilityAddTraits(.isHeader)
                Spacer()
                Button("Back to diary") { model.whatIfTrip = nil }.buttonStyle(LinkStyle())
            }
            .padding(.horizontal, margin)
            Text("\(trip.origin.name) to \(trip.destination.name) at \(trip.clock()), \(trip.modeText.lowercased()), \(trip.minutes) min")
                .font(.small).foregroundStyle(Ink.soft).padding(.horizontal, margin)
            ScrollView {
                VStack(alignment: .leading, spacing: 16) {
                    VStack(alignment: .leading, spacing: 0) {
                        Text("Imagine the conditions were").font(.small).foregroundStyle(Ink.soft)
                        Flow(spacing: 14) { ForEach(WhatIfAnswer.Condition.allCases, id: \.self, content: conditionButton) }
                    }
                    VStack(alignment: .leading, spacing: 0) {
                        Text("To get to \(trip.destination.name), I would").font(.question).accessibilityAddTraits(.isHeader)
                        ForEach(WhatIfAnswer.Choice.allCases, id: \.self) { choice in
                            TickLine(title: choice.label, isOn: reply.choice == choice) { change { $0.choice = $0.choice == choice ? nil : choice } }
                        }
                    }
                    detail(reply)
                    VStack(alignment: .leading, spacing: 0) {
                        Text("Circle what decides it").font(.small).foregroundStyle(Ink.soft)
                        Flow(spacing: 2) { ForEach(WhatIfAnswer.reasons, id: \.self) { reasonButton($0, isOn: reply.reasons.contains($0)) } }
                    }
                }
                .padding(EdgeInsets(top: 12, leading: margin, bottom: 16, trailing: margin))
            }
            .scrollDismissesKeyboard(.interactively)
            VStack(alignment: .leading, spacing: 2) {
                Line().stroke(Ink.red, style: StrokeStyle(lineWidth: 2, dash: [6, 4])).frame(height: 2).padding(.bottom, 4).accessibilityHidden(true)
                Text(model.answerText(for: trip).map { $0 + "." } ?? "I would…").font(.hand(21)).foregroundStyle(Ink.red)
                Text("Hypothetical: an answer in hindsight, not a forecast.").font(.note).foregroundStyle(Ink.soft)
            }
            .padding(EdgeInsets(top: 0, leading: margin, bottom: 14, trailing: margin))
        }
        .onChange(of: trip.id) { condition = .asItWas }
    }

    @ViewBuilder private func detail(_ reply: WhatIfAnswer.Reply) -> some View {
        switch reply.choice {
        case .mode:
            VStack(alignment: .leading, spacing: 0) {
                Text("Which way?").font(.small).foregroundStyle(Ink.soft)
                ForEach(ways, id: \.self) { way in
                    let pace = Pace(way, from: model.travel?.trips ?? []), metres = trip.distance
                    TickLine(title: way.label, note: note(way, pace), value: pace.flatMap { p in metres.map { "~\(p.minutes(for: $0)) min" } } ?? "No estimate",
                             isOn: reply.way == way) { change { $0.way = $0.way == way ? nil : way } }
                }
            }
        case .time:
            VStack(alignment: .leading, spacing: 0) {
                Text("Leave at \(trip.clock(reply.shiftMinutes))").font(.system(.body, design: .serif, weight: .semibold))
                Slider(value: Binding(get: { Double(reply.shiftMinutes) }, set: { value in change { $0.shiftMinutes = Int(value) } }), in: -90...90, step: 5)
                    .tint(Ink.red).frame(minHeight: 44).accessibilityLabel("Departure time").accessibilityValue(trip.clock(reply.shiftMinutes))
                Text(reply.shiftMinutes == 0 ? "The time you actually left" : "\(abs(reply.shiftMinutes)) min \(reply.shiftMinutes < 0 ? "earlier" : "later") than you left").font(.small).foregroundStyle(Ink.soft)
            }
        case .place:
            VStack(alignment: .leading, spacing: 0) {
                TextField("Where instead?", text: Binding(get: { reply.place }, set: { value in change { $0.place = value } }), prompt: Text("Where instead?").foregroundStyle(Ink.soft))
                    .font(.hand(22)).foregroundStyle(Ink.red).frame(minHeight: 44)
                Rule(isHeavy: true)
            }
        case .same, .stay, nil: EmptyView()
        }
    }

    private var ways: [WhatIfAnswer.Way] {
        let used: WhatIfAnswer.Way? = switch trip.modes.count == 1 ? trip.modes[0] : "transit" {
        case "walk": .walk
        case "bicycle", "ebike": .bike
        case "car", "car_driver": .drive
        case "transit", "bus", "subway", "light_rail", "commuter_rail": .transit
        default: nil
        }
        return WhatIfAnswer.Way.allCases.filter { $0 != used }
    }

    private func note(_ way: WhatIfAnswer.Way, _ pace: Pace?) -> String {
        switch way {
        case .drive: "Lab doesn’t know the traffic"
        case .transit: "Lab has no timetable"
        case .bike, .walk:
            pace.map { "At your usual pace, from \($0.tripCount) \($0.tripCount == 1 ? "trip" : "trips"), over the same distance" } ?? "No recorded trip to go by yet"
        }
    }

    private func conditionButton(_ value: WhatIfAnswer.Condition) -> some View {
        Button { condition = value } label: {
            HStack(spacing: 4) {
                Text(value.label)
                if answer[value].choice != nil { Image(systemName: "checkmark").font(.footnote.bold()).accessibilityLabel("answered") }
            }
            .font(.print).padding(.horizontal, 7).padding(.vertical, 3)
            .background(condition == value ? Color(hex: 0xFFF06A) : .clear)
            .overlay(alignment: .bottom) { Line().stroke(Ink.soft, style: StrokeStyle(lineWidth: 1.5, dash: [1.5, 2.5])).frame(height: 1.5) }
            .frame(minHeight: 44).contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityAddTraits(condition == value ? .isSelected : [])
    }

    private func reasonButton(_ reason: String, isOn: Bool) -> some View {
        Button { change { if let index = $0.reasons.firstIndex(of: reason) { $0.reasons.remove(at: index) } else { $0.reasons.append(reason) } } } label: {
            Text(reason).font(.print).padding(.horizontal, 13).frame(minHeight: 44)
                .overlay { if isOn { HandCircle().stroke(Ink.red, style: StrokeStyle(lineWidth: 2.2, lineCap: .round)).padding(.vertical, 3) } }
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityAddTraits(isOn ? .isSelected : [])
    }
}

private struct TickLine: View {
    let title: String
    var note: String?
    var value: String?
    let isOn: Bool
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            VStack(spacing: 0) {
                HStack(spacing: 10) {
                    TickBox(isOn: isOn).frame(width: 24, height: 24)
                    VStack(alignment: .leading, spacing: 0) {
                        Text(title).font(note == nil ? .print : .system(.body, design: .serif, weight: .semibold))
                        if let note { Text(note).font(.small).foregroundStyle(Ink.soft) }
                    }
                    Spacer(minLength: 8)
                    if let value { Text(value).font(.print).fixedSize() }
                }
                .padding(.vertical, 4).frame(minHeight: 45)
                Rule()
            }
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityElement(children: .combine)
        .accessibilityAddTraits(isOn ? [.isButton, .isSelected] : .isButton)
    }
}

private struct TickBox: View {
    let isOn: Bool
    var body: some View {
        Canvas { context, _ in
            var box = Path()
            box.addLines([CGPoint(x: 4, y: 5.5), CGPoint(x: 19.5, y: 4.5), CGPoint(x: 20, y: 19.5), CGPoint(x: 4.5, y: 20)])
            box.closeSubpath()
            context.stroke(box, with: .color(Ink.main), style: StrokeStyle(lineWidth: 1.8, lineJoin: .round))
            guard isOn else { return }
            var tick = Path()
            tick.addLines([CGPoint(x: 6, y: 12), CGPoint(x: 11, y: 18), CGPoint(x: 22, y: 2)])
            context.stroke(tick, with: .color(Color(hex: 0xC4144D)), style: StrokeStyle(lineWidth: 3, lineCap: .round, lineJoin: .round))
        }
        .accessibilityHidden(true)
    }
}

private struct HandCircle: Shape {
    func path(in rect: CGRect) -> Path {
        func p(_ x: CGFloat, _ y: CGFloat) -> CGPoint { CGPoint(x: rect.minX + x / 100 * rect.width, y: rect.minY + y / 40 * rect.height) }
        var path = Path()
        path.move(to: p(14, 9))
        path.addCurve(to: p(94, 13), control1: p(34, 1), control2: p(80, 1))
        path.addCurve(to: p(42, 37), control1: p(104, 26), control2: p(74, 38))
        path.addCurve(to: p(6, 15), control1: p(12, 36), control2: p(-2, 26))
        path.addCurve(to: p(52, 4), control1: p(11, 8), control2: p(28, 4))
        return path
    }
}

private struct Line: Shape {
    func path(in rect: CGRect) -> Path { Path { $0.addLines([CGPoint(x: rect.minX, y: rect.midY), CGPoint(x: rect.maxX, y: rect.midY)]) } }
}

/// Lays words out in lines, wrapping like text.
private struct Flow: Layout {
    var spacing: CGFloat

    private func arrange(_ views: Subviews, width: CGFloat) -> (points: [CGPoint], size: CGSize) {
        var points: [CGPoint] = [], x: CGFloat = 0, y: CGFloat = 0, line: CGFloat = 0, widest: CGFloat = 0
        for view in views {
            let size = view.sizeThatFits(ProposedViewSize(width: width, height: nil))
            if x > 0, x + size.width > width { (x, y, line) = (0, y + line, 0) }
            points.append(CGPoint(x: x, y: y))
            x += size.width + spacing
            line = max(line, size.height)
            widest = max(widest, x - spacing)
        }
        return (points, CGSize(width: widest, height: y + line))
    }

    func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) -> CGSize { arrange(subviews, width: proposal.width ?? .infinity).size }
    func placeSubviews(in bounds: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) {
        for (view, point) in zip(subviews, arrange(subviews, width: bounds.width).points) {
            view.place(at: CGPoint(x: bounds.minX + point.x, y: bounds.minY + point.y), proposal: ProposedViewSize(width: bounds.width, height: nil))
        }
    }
}
