import Foundation
import CoreLocation

@main struct PlaybackChecks {
    static func check(_ route: GPXRoute, _ settings: RoutePlayback, seconds: Double) throws -> PlaybackPlan {
        let plan = try PlaybackPlan(route: route, playback: settings)
        let distances = GPXRoute.distances(plan.points)
        precondition(abs(plan.interval * Double(plan.points.count - 1) - seconds) < 0.05)
        precondition(abs(distances.last! / route.meters - 1) < 0.01)
        precondition(plan.points[0].latitude == route.points[0].latitude)
        precondition(plan.points.last!.longitude == route.points.last!.longitude)
        // 每一段都应在单次更新中完成，包括只有几厘米的段尾。
        for (a, b) in zip(distances, distances.dropFirst()) {
            precondition(b - a <= plan.speed * plan.interval)
        }
        return plan
    }

    @MainActor static func main() throws {
        let folder = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: folder) }
        let file = folder.appendingPathComponent("test.gpx")
        func load(_ xml: String) throws -> [GPXRoute] {
            try xml.write(to: file, atomically: true, encoding: .utf8)
            return try GPXRoute.load(file)
        }
        let single = try load(#"<gpx><wpt lat="30" lon="104"/></gpx>"#)[0]
        precondition(single.points.count == 1 && single.meters == 0)
        precondition((try? PlaybackPlan(route: single, playback: .init())) == nil)
        let timed = """
        <gpx xmlns="http://www.topografix.com/GPX/1/1">
          <metadata><time>2000-01-01T00:00:00Z</time></metadata>
          <wpt lat="30" lon="104"><time>2026-01-01T08:00:00.500+08:00</time></wpt>
          <wpt lat="30.0001" lon="104"><time>2026-01-01T00:00:02.500Z</time></wpt>
          <wpt lat="30.0001" lon="104"><time>2026-01-01T00:00:06.500Z</time></wpt>
          <wpt lat="30.0002" lon="104"><time>2026-01-01T00:00:10.500Z</time></wpt>
        </gpx>
        """
        let route = try load(timed)[0]
        precondition(route.timing == .recorded([0, 2, 6, 10]))
        let original = RoutePlayback(mode: .original, kmh: 12.5, multiplier: 2)
        let plan = try check(route, original, seconds: 5)
        precondition(plan.points[1].latitude == plan.points[3].latitude)
        let restored = try PropertyListDecoder().decode(LocationEntry.self, from: PropertyListEncoder().encode(
            LocationEntry(device: "test", route: route, playback: original)))
        precondition(restored.duration == 5 && restored.settings == original && restored.savedRoute?.timing == route.timing)
        precondition(restored.position(at: restored.sent.addingTimeInterval(2)).latitude == 30.0001)
        precondition(abs(restored.position(at: restored.sent.addingTimeInterval(4)).latitude - 30.00015) < 1e-9)
        let raw = try PropertyListEncoder().encode(restored)
        var old = try PropertyListSerialization.propertyList(from: raw, format: nil) as! [String: Any]
        old.removeValue(forKey: "playback")
        old.removeValue(forKey: "timing")
        let legacy = try PropertyListDecoder().decode(LocationEntry.self, from: PropertyListSerialization.data(fromPropertyList: old, format: .binary, options: 0))
        precondition(legacy.settings.mode == .constant && legacy.savedRoute?.timing == .missing)
        for bad in ["01.500", "02.500", "not-a-date"] {
            let broken = try load(timed.replacingOccurrences(of: "06.500", with: bad))[0]
            precondition(broken.timing == .invalid && original.duration(broken) == nil)
            _ = try PlaybackPlan(route: broken, playback: .init())
        }
        let untimed = try load(#"<gpx><rte><rtept lat="30" lon="104"/><rtept lat="30.0001" lon="104"/></rte></gpx>"#)[0]
        precondition(untimed.timing == .missing)
        _ = try check(untimed, .init(mode: .original, sampleInterval: 5), seconds: 5)
        let multi = try load("""
        <gpx><trk><trkseg><trkpt lat="1" lon="2"><time>2026-01-01T00:00:00Z</time></trkpt>
        <trkpt lat="1.001" lon="2"/></trkseg><trkseg><trkpt lat="0" lon="179.999"/>
        <trkpt lat="0" lon="-179.999"/></trkseg></trk></gpx>
        """)
        precondition(multi.count == 2 && multi[0].timing == .invalid && multi[1].timing == .missing)
        let crossing = try PlaybackPlan(route: multi[1], playback: .init())
        precondition(crossing.points.allSatisfy { abs($0.longitude) >= 179.999 })
        print("PASS: fixed waypoint, time zones, pauses, rate changes, invalid timing, segments and history")

        for name in CommandLine.arguments.dropFirst() {
            let gpx = try GPXRoute.load(URL(fileURLWithPath: name))[0]
            if gpx.points.count == 1 { print(gpx.name, "fixed"); continue }
            if name.hasSuffix("_timed.gpx") {
                guard case .recorded(let seconds) = gpx.timing else { fatalError("missing timestamps") }
                precondition(seconds == seconds.indices.map(Double.init))
            }
            let seconds = Double(gpx.points.count - 1)
            for factor in [0.8, 1.0, 1.2, 1.5, 2] {
                _ = try check(gpx, .init(mode: .original, multiplier: factor), seconds: seconds / factor)
            }
            for kmh in [7.5, 10.0, 12.0, 12.5, 15.0] {
                _ = try check(gpx, .init(kmh: kmh), seconds: gpx.meters * 3.6 / kmh)
            }
            print("PASS:", gpx.name, gpx.points.count, "points")
        }
    }
}
