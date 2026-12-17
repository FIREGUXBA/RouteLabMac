import Foundation
import CoreLocation

struct GPXRoute: Identifiable {
    enum Timing: Codable, Equatable {
        case recorded([TimeInterval])
        case missing
        case invalid
    }

    let id = UUID()
    let name: String
    let points: [CLLocationCoordinate2D]
    let meters: Double
    // 地图规划的路线没有 GPX 时间来源。
    var timing: Timing? = nil

    static func load(_ url: URL) throws -> [GPXRoute] {
        let reader = GPXReader()
        guard let parser = XMLParser(contentsOf: url) else { throw Issue("无法读取 GPX 文件") }
        parser.delegate = reader
        parser.shouldProcessNamespaces = true
        parser.shouldResolveExternalEntities = false
        guard parser.parse(), reader.path.isEmpty else { throw Issue("GPX 格式或坐标无效，请检查文件。") }
        let segments = !reader.tracks.isEmpty ? reader.tracks : !reader.routes.isEmpty ? reader.routes : [reader.waypoints]
        if reader.tracks.isEmpty, reader.routes.isEmpty, reader.waypoints.count == 1 {
            return [GPXRoute(name: url.lastPathComponent, points: reader.waypoints.points, meters: 0, timing: .missing)]
        }
        let result = segments.compactMap { segment -> GPXRoute? in
            let points = segment.points
            guard points.count > 1 else { return nil }
            let meters = Self.distances(points).last ?? 0
            guard meters.isFinite, meters > 0 else { return nil }
            return GPXRoute(name: url.lastPathComponent, points: points, meters: meters, timing: segment.timing)
        }
        guard !result.isEmpty else { throw Issue("需要单个定位点或至少两个不同的有效轨迹点。") }
        return result
    }

    static func distances(_ points: [CLLocationCoordinate2D]) -> [Double] {
        var previous: CLLocation?
        var meters = 0.0
        return points.map { point in
            let location = CLLocation(latitude: point.latitude, longitude: point.longitude)
            if let previous { meters += location.distance(from: previous) }
            previous = location
            return meters
        }
    }
}

private struct GPXSegment {
    var points: [CLLocationCoordinate2D] = []
    var dates: [Date?] = []
    var hasTime = false
    var count: Int { points.count }

    var timing: GPXRoute.Timing {
        guard hasTime else { return .missing }
        guard let origin = dates.first ?? nil else { return .invalid }
        var offsets: [TimeInterval] = []
        for date in dates {
            guard let date else { return .invalid }
            let offset = date.timeIntervalSince(origin)
            guard offset.isFinite, offset > (offsets.last ?? -1) else { return .invalid }
            offsets.append(offset)
        }
        return .recorded(offsets)
    }
}

private final class GPXReader: NSObject, XMLParserDelegate {
    var path: [String] = []
    var tracks: [GPXSegment] = []
    var routes: [GPXSegment] = []
    var waypoints = GPXSegment()
    private var timeText: String?
    private let seconds = Date.ISO8601FormatStyle()
    private let fractional = Date.ISO8601FormatStyle(includingFractionalSeconds: true)

    private func updateSegment(_ update: (inout GPXSegment) -> Void) {
        switch path {
        case ["gpx", "trk", "trkseg", "trkpt"]: update(&tracks[tracks.count - 1])
        case ["gpx", "rte", "rtept"]: update(&routes[routes.count - 1])
        case ["gpx", "wpt"]: update(&waypoints)
        default: break
        }
    }

    func parser(_ parser: XMLParser, didStartElement elementName: String, namespaceURI: String?,
                qualifiedName: String?, attributes attrs: [String: String]) {
        if elementName == "time" { updateSegment { _ in timeText = "" } }
        path.append(elementName)
        switch path {
        case ["gpx", "trk", "trkseg"]: tracks.append(GPXSegment())
        case ["gpx", "rte"]: routes.append(GPXSegment())
        default:
            updateSegment { segment in
                guard let lat = attrs["lat"].flatMap(Double.init), let lon = attrs["lon"].flatMap(Double.init),
                      lat.isFinite, lon.isFinite, CLLocationCoordinate2DIsValid(.init(latitude: lat, longitude: lon))
                else { parser.abortParsing(); return }
                segment.points.append(.init(latitude: lat, longitude: lon))
                segment.dates.append(nil)
            }
        }
    }

    func parser(_ parser: XMLParser, foundCharacters string: String) {
        timeText?.append(string)
    }

    func parser(_ parser: XMLParser, didEndElement elementName: String, namespaceURI: String?, qualifiedName: String?) {
        path.removeLast()
        if elementName == "time", let text = timeText?.trimmingCharacters(in: .whitespacesAndNewlines) {
            timeText = nil
            let date = (try? seconds.parse(text)) ?? (try? fractional.parse(text))
            updateSegment { segment in
                segment.hasTime = true
                segment.dates[segment.count - 1] = date
            }
        }
    }
}
