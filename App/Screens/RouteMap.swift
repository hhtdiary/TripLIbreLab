import LabCore
import SwiftUI

/// The day's routes in ink on the page. Drawn from recorded coordinates only: no map tiles, no network.
struct RouteMap: View {
    @Environment(AppModel.self) private var model

    var body: some View {
        let day = model.day, focus = model.selectedTrip
        Canvas { context, size in
            guard let day else { return }
            let all = day.trips.compactMap { trip in model.tracks[trip.id].map { (trip, $0) } }.filter { !$0.1.isEmpty }
            let chosen = all.filter { $0.0.id == focus }
            let framed = (model.showsWholeDay || chosen.isEmpty ? all : chosen).flatMap(\.1.coordinates)
            guard let origin = framed.first else {
                context.draw(Text("No locations were recorded").font(.note).foregroundStyle(Ink.soft), at: CGPoint(x: size.width / 2, y: size.height / 2))
                return
            }
            let spots = framed.map { $0.offset(from: origin) }
            let minX = spots.map(\.x).min() ?? 0, maxX = spots.map(\.x).max() ?? 0
            let minY = spots.map(\.y).min() ?? 0, maxY = spots.map(\.y).max() ?? 0
            // Never closer than 300 m across, so a short walk doesn't fill the page with GPS noise.
            let scale = min((size.width - 110) / max(maxX - minX, 300), (size.height - 80) / max(maxY - minY, 300))
            func point(_ place: Coordinate) -> CGPoint {
                let spot = place.offset(from: origin)
                return CGPoint(x: size.width / 2 + (spot.x - (minX + maxX) / 2) * scale, y: size.height / 2 + (spot.y - (minY + maxY) / 2) * scale)
            }
            for (trip, track) in all.filter({ $0.0.id != focus }) + chosen {
                let isChosen = trip.id == focus
                for line in track.lines {
                    var path = Path()
                    path.addLines(line.path.map(point))
                    let width: CGFloat = isChosen ? 5 : 3
                    context.stroke(path, with: .color(isChosen ? Ink.pen : Ink.faint),
                                   style: StrokeStyle(lineWidth: width, lineCap: .round, lineJoin: .round, dash: line.isGuess ? [0.1, width * 2.2] : []))
                }
            }
            drawStops(day, chosen.first?.0, context, size, point)
            if let position = model.position {
                let dot = Path(ellipseIn: CGRect(origin: point(position), size: .zero).insetBy(dx: -9, dy: -9))
                context.fill(dot, with: .color(Ink.dot))
                context.stroke(dot, with: .color(Ink.paper), lineWidth: 3)
            }
        }
        // Routes that run off the map fade out instead of being cut.
        .mask { LinearGradient(stops: [.init(color: .clear, location: 0), .init(color: .black, location: 0.08), .init(color: .black, location: 0.92), .init(color: .clear, location: 1)], startPoint: .top, endPoint: .bottom) }
        .accessibilityElement()
        .accessibilityLabel("Route sketch. \(model.place)")
    }

    private func drawStops(_ day: DiaryDay, _ chosen: Trip?, _ context: GraphicsContext, _ size: CGSize, _ point: (Coordinate) -> CGPoint) {
        var taken: [CGRect] = [], seen: Set<String> = []
        let first = chosen.map { [$0.origin, $0.destination] } ?? []
        for stop in first + day.stops {
            guard let place = stop.coordinate, seen.insert(stop.placeID ?? stop.id).inserted else { continue }
            let spot = point(place)
            guard CGRect(origin: .zero, size: size).insetBy(dx: 8, dy: 8).contains(spot) else { continue }
            let pin = Path(ellipseIn: CGRect(origin: spot, size: .zero).insetBy(dx: -5, dy: -5))
            context.fill(pin, with: .color(Ink.paper))
            context.stroke(pin, with: .color(Ink.main), lineWidth: 2.5)
            let text = context.resolve(Text(stop.name).font(.hand(19)).foregroundStyle(Ink.main))
            let box = text.measure(in: CGSize(width: size.width * 0.6, height: 60))
            let x = min(max(spot.x, box.width / 2 + 8), size.width - box.width / 2 - 8)
            // Above the pin, or below it if something is already written there. Otherwise the pin goes unnamed.
            let places = [spot.y - box.height / 2 - 10, spot.y + box.height / 2 + 10].map {
                CGRect(x: x - box.width / 2, y: $0 - box.height / 2, width: box.width, height: box.height)
            }
            guard let free = places.first(where: { box in box.minY >= 0 && box.maxY <= size.height && !taken.contains { $0.intersects(box) } }) else { continue }
            taken.append(free)
            context.draw(text, in: free)
        }
    }
}
