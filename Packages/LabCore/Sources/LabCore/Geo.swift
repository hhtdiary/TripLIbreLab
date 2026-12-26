import Foundation

public struct Coordinate: Hashable, Sendable {
    public var latitude: Double
    public var longitude: Double

    public init(_ latitude: Double, _ longitude: Double) {
        self.latitude = latitude
        self.longitude = longitude
    }

    /// Metres east and south of a reference. Good enough at the scale of a day's travel on a page.
    public func offset(from origin: Coordinate) -> (x: Double, y: Double) {
        let perDegree = 111_195.0
        // The short way round, so a day that crosses the antimeridian stays in one piece.
        let turn = (longitude - origin.longitude).remainder(dividingBy: 360)
        return (turn * perDegree * cos(origin.latitude * .pi / 180), (origin.latitude - latitude) * perDegree)
    }

    public func distance(to other: Coordinate) -> Double {
        let a = latitude * .pi / 180, b = other.latitude * .pi / 180
        let dLat = b - a, dLon = (other.longitude - longitude) * .pi / 180
        let h = pow(sin(dLat / 2), 2) + cos(a) * cos(b) * pow(sin(dLon / 2), 2)
        return 2 * 6_371_008.8 * asin(min(1, h.squareRoot()))
    }

    func interpolated(to other: Coordinate, _ fraction: Double) -> Coordinate {
        let turn = (other.longitude - longitude).remainder(dividingBy: 360)
        return Coordinate(latitude + (other.latitude - latitude) * fraction, longitude + turn * fraction)
    }

    /// Distance to the straight line between two nearby points.
    func distance(toSegment a: Coordinate, _ b: Coordinate) -> Double {
        let p = a.offset(from: self), q = b.offset(from: self)
        let dx = q.x - p.x, dy = q.y - p.y, length = dx * dx + dy * dy
        let t = length == 0 ? 0 : max(0, min(1, -(p.x * dx + p.y * dy) / length))
        return hypot(p.x + t * dx, p.y + t * dy)
    }
}

/// Google encoded polyline, precision 1e-5, (lat, lon): how TripLibre stores `route_polyline`.
public enum Polyline {
    /// Returns an empty path if the text is damaged, so a bad row draws nothing instead of a wrong route.
    public static func decode(_ text: String) -> [Coordinate] {
        var path: [Coordinate] = [], latitude = 0, longitude = 0
        var bytes = Array(text.utf8)[...]
        func next() -> Int? {
            var result = 0, shift = 0
            while let byte = bytes.popFirst() {
                guard (63...126).contains(byte), shift < 60 else { return nil }
                let value = Int(byte) - 63
                result |= (value & 31) << shift
                shift += 5
                if value < 32 { return result & 1 == 1 ? ~(result >> 1) : result >> 1 }
            }
            return nil
        }
        while !bytes.isEmpty {
            guard let dLat = next(), let dLon = next() else { return [] }
            latitude += dLat
            longitude += dLon
            guard abs(latitude) <= 9_000_000, abs(longitude) <= 18_000_000 else { return [] }
            path.append(Coordinate(Double(latitude) / 1e5, Double(longitude) / 1e5))
        }
        return path
    }
}
