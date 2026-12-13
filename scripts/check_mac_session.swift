import Foundation
import CoreLocation

@main struct SessionChecks {
    @MainActor static func main() async throws {
        let fixture = #"{"result":{"devices":[{"properties":{"hardware":{"deviceType":"iPhone","udid":"A"},"connection":{"state":"connected","transportType":"localNetwork","pairingState":"paired"}}},{"properties":{"hardware":{"deviceType":"iPhone","udid":"B","reality":"simulated"}}}]}}"#
        let phones = try Phone.parse(Data(fixture.utf8))
        precondition(phones.count == 1 && phones[0].transport == "Wi-Fi")
        let point = CLLocationCoordinate2D(latitude: 30.703, longitude: 104.054)
        let roundTrip = point.gcj.fromGCJ
        precondition(abs(point.latitude - roundTrip.latitude) < 1e-8 && abs(point.longitude - roundTrip.longitude) < 1e-8)
        var calls: [String] = []
        var routeFile: URL?
        var failure = false
        let storage = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString + ".plist")
        defer { try? FileManager.default.removeItem(at: storage) }
        let session = Session(history: LocationHistory(url: storage)) { args in
            calls.append(args[4])
            if args[4] == "route" {
                let file = URL(fileURLWithPath: args.last!)
                routeFile = file
                let config = try JSONSerialization.jsonObject(with: Data(contentsOf: file)) as! [String: Any]
                precondition(config["speed"] as? Double == 3 && config["mode"] as? String == "interval")
                precondition((config["waypoints"] as? [[String: Double]])?.count == 2)
            }
            if failure { throw Issue("Lost connection") }
        }
        session.phones = phones
        session.selected = "A"
        await session.locate(point)
        precondition(session.target != nil && calls == ["coordinate"])
        session.switchTo("B")
        precondition(session.latest == nil)
        precondition(session.target == nil && calls == ["coordinate"])
        session.switchTo("A")
        failure = true
        await session.locate(point)
        precondition(session.canSend && !session.status.isEmpty)
        precondition(session.history.entries.count == 1 && session.latest?.position(at: Date()).latitude == point.latitude)
        failure = false
        await session.locate(point)
        precondition(session.target != nil && session.status.isEmpty && calls == Array(repeating: "coordinate", count: 3))
        let url = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString + ".gpx")
        defer { try? FileManager.default.removeItem(at: url) }
        let pair = #"<trkpt lat="30" lon="104"/><trkpt lat="30.001" lon="104"/>"#
        try "<gpx xmlns='http://www.topografix.com/GPX/1/1'><trk><trkseg>\(pair)</trkseg><trkseg>\(pair)</trkseg></trk></gpx>".write(to: url, atomically: true, encoding: .utf8)
        let tracks = try GPXRoute.load(url)
        precondition(tracks.count == 2 && (110...112).contains(tracks[0].meters))
        try "<gpx><rte>\(pair.replacingOccurrences(of: "trkpt", with: "rtept"))</rte></gpx>".write(to: url, atomically: true, encoding: .utf8)
        let route = try GPXRoute.load(url)[0]
        await session.play(route, kmh: 10.8)
        let entry = session.latest!
        let halfway = entry.position(at: entry.sent.addingTimeInterval(entry.duration / 2))
        precondition(abs(halfway.latitude - 30.0005) < 0.000001)
        session.history.toggle(entry.id)
        let restored = LocationHistory(url: storage)
        precondition(restored.entries.count == 3 && restored.entries.first?.favorite == true && restored.entries.first?.samples.count == 2)
        precondition(session.activeRoute == route.id && !FileManager.default.fileExists(atPath: routeFile!.path))
        session.switchTo("B")
        precondition(session.activeRoute == nil && calls.count == 4 && calls.last == "route")
        session.switchTo("A")
        failure = true
        await session.restoreLocation()
        precondition(session.latest?.id == entry.id && !session.status.isEmpty)
        failure = false
        await session.restoreLocation()
        precondition(session.latest == nil && calls.last == "clear")
        let reloaded = Session(history: LocationHistory(url: storage))
        reloaded.selected = "A"
        precondition(reloaded.latest == nil && reloaded.history.entries.first?.favorite == true)
        await session.locate(point)
        precondition(session.latest != nil)
        await session.restoreLocation()
        precondition(session.latest == nil && session.target == nil)
        try "<gpx><wpt lat='95' lon='0'/></gpx>".write(to: url, atomically: true, encoding: .utf8)
        precondition((try? GPXRoute.load(url)) == nil)
        for name in CommandLine.arguments.dropFirst() {
            let file = try GPXRoute.load(URL(fileURLWithPath: name))[0]
            print(file.name, file.points.count, Int(file.meters), "m")
        }
        print("PASS: discovery, coordinates, GPX, switch and retry")
    }
}
