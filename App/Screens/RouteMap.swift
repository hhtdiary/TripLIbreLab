import LabCore
import MapKit
import SwiftUI

/// The day's routes in ink on a quiet Apple map. Without a connection the map stays blank, and the ink is still there.
struct RouteMap: View {
    @Environment(AppModel.self) private var model
    @State private var isEnlarged = false

    var body: some View {
        InkMap(isInteractive: false)
            .accessibilityElement()
            .accessibilityLabel("Route map. \(model.place)")
            .clipShape(RoundedRectangle(cornerRadius: 4))
            .overlay { RoundedRectangle(cornerRadius: 4).stroke(Ink.main, lineWidth: 1.5).allowsHitTesting(false) }
            .overlay(alignment: .topTrailing) {
                Button { isEnlarged = true } label: {
                    Image(systemName: "arrow.up.left.and.arrow.down.right").font(.footnote.bold())
                        .frame(width: 32, height: 32).background(Ink.paper, in: Circle()).overlay { Circle().stroke(Ink.main, lineWidth: 1.5) }
                        .frame(width: 44, height: 44).contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .accessibilityLabel("Enlarge map")
            }
            .fullScreenCover(isPresented: $isEnlarged) {
                InkMap(isInteractive: true)
                    .ignoresSafeArea()
                    .overlay(alignment: .topTrailing) {
                        Button("Done") { isEnlarged = false }
                            .font(.system(.body, design: .serif, weight: .bold)).foregroundStyle(Ink.main)
                            .padding(.horizontal, 18).frame(minHeight: 44).background(Ink.paper, in: Capsule())
                            .overlay { Capsule().stroke(Ink.main, lineWidth: 1.5) }
                            .buttonStyle(.plain).padding(16)
                    }
            }
    }
}

/// An MKMapView, so that moving the dot 30 times a second leaves the routes and the map alone.
private struct InkMap: UIViewRepresentable {
    @Environment(AppModel.self) private var model
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    let isInteractive: Bool

    func makeCoordinator() -> Coordinator { Coordinator() }

    func makeUIView(context: Context) -> FramedMapView {
        let map = FramedMapView()
        let look = MKStandardMapConfiguration(elevationStyle: .flat, emphasisStyle: .muted)
        look.pointOfInterestFilter = .excludingAll
        map.preferredConfiguration = look
        map.overrideUserInterfaceStyle = .light
        map.showsCompass = false
        map.isPitchEnabled = false
        map.isRotateEnabled = false
        map.isScrollEnabled = isInteractive   // on the page, a drag scrolls the page
        map.isZoomEnabled = isInteractive
        map.isUserInteractionEnabled = isInteractive
        map.delegate = context.coordinator
        return map
    }

    func updateUIView(_ map: FramedMapView, context: Context) {
        guard let day = model.day else { return }
        let shown = Coordinator.Shown(day: day.key, routes: day.trips, chosen: model.selectedTrip, isWholeDay: model.showsWholeDay)
        if context.coordinator.shown != shown {
            let isNewDay = context.coordinator.shown?.day != shown.day
            context.coordinator.shown = shown
            context.coordinator.draw(day, model.tracks, shown, on: map)
            map.frameRoute(animated: !isNewDay && !reduceMotion)
        }
        context.coordinator.moveDot(to: model.position, on: map)
    }

    @MainActor final class Coordinator: NSObject, MKMapViewDelegate {
        struct Shown: Equatable {
            let day: DayKey, routes: [Trip], chosen: String?, isWholeDay: Bool
        }
        var shown: Shown?
        private let dot = MapMark(.dot)

        func draw(_ day: DiaryDay, _ tracks: [String: TripTrack], _ shown: Shown, on map: FramedMapView) {
            map.removeOverlays(map.overlays)
            map.removeAnnotations(map.annotations)
            let all = day.trips.compactMap { trip in tracks[trip.id].map { (trip: trip, track: $0) } }.filter { !$0.track.isEmpty }
            let chosen = all.filter { $0.trip.id == shown.chosen }

            for (trip, track) in all.filter({ $0.trip.id != shown.chosen }) + chosen {
                let isChosen = trip.id == shown.chosen
                for line in track.lines {
                    let path = line.path.map(\.mapKit)
                    if isChosen && !line.isGuess { map.addOverlay(InkLine.make(path, .halo), level: .aboveLabels) }
                    map.addOverlay(InkLine.make(path, isChosen ? .chosen : .other, isGuess: line.isGuess), level: .aboveLabels)
                }
            }

            // The two ends of the chosen trip are always named, one above and one below so they can't cover each other.
            let ends = chosen.first.map { [$0.trip.origin, $0.trip.destination] } ?? []
            let north = ends.compactMap(\.coordinate?.latitude).max()
            var seen: Set<String> = []
            for stop in ends + day.stops {
                guard let place = stop.coordinate, seen.insert(stop.placeID ?? stop.id).inserted else { continue }
                let isEnd = ends.contains(stop)
                map.addAnnotation(MapMark(.pin, at: place))
                map.addAnnotation(MapMark(.name(stop.name, isAbove: !isEnd || place.latitude == north, isEnd: isEnd), at: place))
            }

            let framed = (shown.isWholeDay || chosen.isEmpty ? all : chosen).flatMap(\.track.coordinates).map { MKMapPoint($0.mapKit) }
            map.route = framed.isEmpty ? nil : framed.reduce(MKMapRect.null) { $0.union(MKMapRect(origin: $1, size: MKMapSize())) }
        }

        func moveDot(to place: Coordinate?, on map: MKMapView) {
            guard let place else { return map.removeAnnotation(dot) }
            dot.coordinate = place.mapKit
            if map.view(for: dot) == nil, !map.annotations.contains(where: { $0 === dot }) { map.addAnnotation(dot) }
        }

        func mapView(_ mapView: MKMapView, rendererFor overlay: MKOverlay) -> MKOverlayRenderer {
            guard let line = overlay as? InkLine else { return MKOverlayRenderer(overlay: overlay) }
            let ink = MKPolylineRenderer(polyline: line)
            ink.lineCap = .round
            ink.lineJoin = .round
            switch line.style {
            case .halo: (ink.strokeColor, ink.lineWidth) = (UIColor(Ink.paper), 9)
            case .chosen: (ink.strokeColor, ink.lineWidth) = (UIColor(Ink.pen), 5)
            case .other: (ink.strokeColor, ink.lineWidth) = (UIColor(Color(hex: 0x7D88C9)), 3)
            }
            if line.isGuess { ink.lineDashPattern = [0.1, NSNumber(value: ink.lineWidth * 2.2)] }
            return ink
        }

        func mapView(_ mapView: MKMapView, viewFor annotation: MKAnnotation) -> MKAnnotationView? {
            guard let mark = annotation as? MapMark else { return nil }
            let view = MKAnnotationView(annotation: mark, reuseIdentifier: nil)
            view.isEnabled = false
            switch mark.kind {
            case .pin:
                view.image = Self.circle(13, fill: Ink.paper, edge: Ink.main, width: 2.5)
                view.displayPriority = .required
                view.collisionMode = .none
            case .dot:
                view.image = Self.circle(21, fill: Ink.dot, edge: Ink.paper, width: 3)
                view.displayPriority = .required
                view.collisionMode = .none
                view.zPriority = .max
            case .name(let text, let isAbove, let isEnd):
                let label = UILabel()
                label.text = text.trimmingCharacters(in: .whitespaces)
                label.font = UIFontMetrics(forTextStyle: .body).scaledFont(for: HandText.font(17), maximumPointSize: 28)
                label.textColor = UIColor(Ink.main)
                label.textAlignment = .center
                label.backgroundColor = UIColor(Ink.paper).withAlphaComponent(0.88)
                label.layer.cornerRadius = 5
                label.clipsToBounds = true
                let size = label.intrinsicContentSize
                label.frame = CGRect(x: 0, y: 0, width: min(size.width + 10, 190), height: size.height + 2)
                view.frame = label.frame
                view.addSubview(label)
                view.centerOffset = CGPoint(x: 0, y: (isAbove ? -1 : 1) * (label.frame.height / 2 + 11))
                view.collisionMode = .rectangle
                view.displayPriority = isEnd ? .required : .defaultLow   // other names give way when it gets crowded
                view.zPriority = isEnd ? .defaultSelected : .defaultUnselected
            }
            return view
        }

        private static func circle(_ size: CGFloat, fill: Color, edge: Color, width: CGFloat) -> UIImage {
            UIGraphicsImageRenderer(size: CGSize(width: size, height: size)).image { _ in
                let path = UIBezierPath(ovalIn: CGRect(x: 0, y: 0, width: size, height: size).insetBy(dx: width / 2, dy: width / 2))
                UIColor(fill).setFill()
                UIColor(edge).setStroke()
                path.lineWidth = width
                path.fill()
                path.stroke()
            }
        }
    }
}

/// Keeps the route in view when the page changes size, such as when an iPad turns.
private final class FramedMapView: MKMapView {
    var route: MKMapRect?
    private var framedSize = CGSize.zero

    override func layoutSubviews() {
        super.layoutSubviews()
        if bounds.size != framedSize { frameRoute(animated: false) }
    }

    func frameRoute(animated: Bool) {
        guard var rect = route, bounds.width > 120, bounds.height > 120 else { return }
        framedSize = bounds.size
        // Never closer than 300 m across, so a short walk still shows the streets around it.
        let least = 300 * MKMapPointsPerMeterAtLatitude(MKMapPoint(x: rect.midX, y: rect.midY).coordinate.latitude)
        rect = rect.insetBy(dx: min(0, (rect.width - least) / 2), dy: min(0, (rect.height - least) / 2))
        setVisibleMapRect(rect, edgePadding: UIEdgeInsets(top: 38, left: 46, bottom: 38, right: 46), animated: animated)
    }
}

private final class InkLine: MKPolyline {
    enum Style { case halo, chosen, other }
    private(set) var style = Style.other
    private(set) var isGuess = false

    static func make(_ path: [CLLocationCoordinate2D], _ style: Style, isGuess: Bool = false) -> InkLine {
        let line = InkLine(coordinates: path, count: path.count)
        line.style = style
        line.isGuess = isGuess
        return line
    }
}

private final class MapMark: NSObject, MKAnnotation {
    enum Kind { case pin, dot, name(String, isAbove: Bool, isEnd: Bool) }
    let kind: Kind
    @objc dynamic var coordinate: CLLocationCoordinate2D

    init(_ kind: Kind, at place: Coordinate = Coordinate(0, 0)) {
        self.kind = kind
        coordinate = place.mapKit
    }
}

private extension Coordinate {
    var mapKit: CLLocationCoordinate2D { CLLocationCoordinate2D(latitude: latitude, longitude: longitude) }
}
