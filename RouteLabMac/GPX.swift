import Foundation
import CoreLocation

struct GPXRoute: Identifiable {
    let id = UUID()
    let name: String
    let points: [CLLocationCoordinate2D]
    let meters: Double

    static func load(_ url: URL) throws -> [GPXRoute] {
        let reader = GPXReader()
        guard let parser = XMLParser(contentsOf: url) else { throw Issue("无法读取 GPX 文件") }
        parser.delegate = reader
        parser.shouldProcessNamespaces = true
        parser.shouldResolveExternalEntities = false
        guard parser.parse(), reader.path.isEmpty else { throw Issue("GPX 格式或坐标无效，请检查文件。") }
        let segments = !reader.tracks.isEmpty ? reader.tracks : !reader.routes.isEmpty ? reader.routes : [reader.waypoints]
        let result = segments.compactMap { points -> GPXRoute? in
            guard points.count > 1 else { return nil }
            let locations = points.map { CLLocation(latitude: $0.latitude, longitude: $0.longitude) }
            let meters = zip(locations, locations.dropFirst()).reduce(0.0) { $0 + $1.0.distance(from: $1.1) }
            guard meters > 0 else { return nil }
            return GPXRoute(name: url.lastPathComponent, points: points, meters: meters)
        }
        guard !result.isEmpty else { throw Issue("需要至少两个不同的有效轨迹点。") }
        return result
    }

    func configuration(kmh: Double) throws -> Data {
        guard kmh.isFinite, kmh > 0 else { throw Issue("速度必须大于零") }
        return try JSONSerialization.data(withJSONObject: [
            "mode": "interval", "interval": 1, "speed": kmh / 3.6,
            "waypoints": points.map { ["latitude": $0.latitude, "longitude": $0.longitude] }
        ])
    }
}

private final class GPXReader: NSObject, XMLParserDelegate {
    var path: [String] = []
    var tracks: [[CLLocationCoordinate2D]] = []
    var routes: [[CLLocationCoordinate2D]] = []
    var waypoints: [CLLocationCoordinate2D] = []

    func parser(_ parser: XMLParser, didStartElement elementName: String, namespaceURI: String?,
                qualifiedName: String?, attributes attrs: [String: String]) {
        path.append(elementName)
        switch path {
        case ["gpx", "trk", "trkseg"]: tracks.append([])
        case ["gpx", "rte"]: routes.append([])
        case ["gpx", "trk", "trkseg", "trkpt"], ["gpx", "rte", "rtept"], ["gpx", "wpt"]:
            guard let lat = attrs["lat"].flatMap(Double.init), let lon = attrs["lon"].flatMap(Double.init),
                  CLLocationCoordinate2DIsValid(.init(latitude: lat, longitude: lon)) else { parser.abortParsing(); return }
            let point = CLLocationCoordinate2D(latitude: lat, longitude: lon)
            if elementName == "trkpt" { tracks[tracks.count - 1].append(point) }
            else if elementName == "rtept" { routes[routes.count - 1].append(point) }
            else { waypoints.append(point) }
        default: break
        }
    }

    func parser(_ parser: XMLParser, didEndElement elementName: String, namespaceURI: String?, qualifiedName: String?) {
        path.removeLast()
    }
}
