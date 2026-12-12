import Foundation
import CoreLocation

// Keep the two project landmarks usable even when online tiles time out.
struct Landmark: Identifiable {
    let id: String
    let center: CLLocationCoordinate2D
    let outline: [CLLocationCoordinate2D]

    static let sites: [Landmark] = [
        ("九里", "jiuli_stadium_wgs84_5km_30min_outer_lanes_xcode", 142),
        ("江夏", "jiangxia_stadium_wgs84_5km_30min_xcode", 145)
    ].compactMap { name, file, seconds in
        guard let url = Bundle.main.url(forResource: file, withExtension: "gpx", subdirectory: "Probe/RouteLab"),
              let doc = try? XMLDocument(contentsOf: url), let root = doc.rootElement() else { return nil }
        let points = root.elements(forName: "wpt").prefix(seconds).compactMap { node -> CLLocationCoordinate2D? in
            guard let a = node.attribute(forName: "lat")?.stringValue.flatMap(Double.init),
                  let b = node.attribute(forName: "lon")?.stringValue.flatMap(Double.init) else { return nil }
            return .init(latitude: a, longitude: b)
        }
        guard let first = points.first else { return nil }
        let lat = points.map(\.latitude), lon = points.map(\.longitude)
        let center = CLLocationCoordinate2D(latitude: (lat.min()! + lat.max()!) / 2, longitude: (lon.min()! + lon.max()!) / 2)
        return Landmark(id: name, center: center, outline: points + [first])
    }
}

struct Issue: LocalizedError {
    let message: String
    init(_ message: String) { self.message = message }
    var errorDescription: String? { message }
}

struct Phone: Identifiable, Equatable {
    let id, name, version, transport, state: String
    let paired: Bool
    var reachable: Bool { paired && state != "unavailable" }
    var status: String {
        if !paired { return "需要配对" }
        if !reachable { return "离线" }
        return state == "connected" ? "已连接" : "已发现"
    }

    static func parse(_ data: Data) throws -> [Phone] {
        typealias Object = [String: Any]
        let root = try JSONSerialization.jsonObject(with: data) as? Object
        guard let rows = (root?["result"] as? Object)?["devices"] as? [Object] else {
            throw Issue("无法识别 devicectl 设备清单，请检查 Xcode 版本。")
        }
        return rows.compactMap { row in
            let fields = row["properties"] as? Object
            let hardware = fields?["hardware"] as? Object ?? row["hardwareProperties"] as? Object
            let info = row["deviceProperties"] as? Object
            let connection = fields?["connection"] as? Object ?? row["connectionProperties"] as? Object
            guard hardware?["deviceType"] as? String == "iPhone",
                  hardware?["reality"] as? String != "simulated",
                  connection?["transportType"] as? String != "sameMachine",
                  let id = hardware?["udid"] as? String ?? row["identifier"] as? String else { return nil }
            let version = (fields?["software"] as? Object)?["osVersionNumber"] as? Object
            let transport: String
            switch connection?["transportType"] as? String {
            case "localNetwork": transport = "Wi-Fi"
            case "wired", "usb": transport = "USB"
            default: transport = "未知连接"
            }
            return Phone(id: id, name: (fields?["state"] as? Object)?["name"] as? String ?? info?["name"] as? String ?? "iPhone",
                         version: version?["stringValue"] as? String ?? info?["osVersionNumber"] as? String ?? "—",
                         transport: transport, state: connection?["state"] as? String ?? connection?["tunnelState"] as? String ?? "unavailable",
                         paired: connection?["pairingState"] as? String == "paired")
        }.sorted { $0.name < $1.name }
    }
}

struct Fix {
    let date: Date
    let location: CLLocation
    let simulated: Bool
    init?(_ line: String) {
        let parts = line.split(separator: " ")
        guard parts.count == 5, parts[0] == "ROUTE_FIX", let time = Double(parts[1]), time.isFinite,
              let lat = Double(parts[2]), let lon = Double(parts[3]),
              CLLocationCoordinate2DIsValid(.init(latitude: lat, longitude: lon)),
              let value = Bool(String(parts[4])) else { return nil }
        date = Date(timeIntervalSince1970: time)
        location = CLLocation(latitude: lat, longitude: lon)
        simulated = value
    }
}

extension CLLocationCoordinate2D {
    var label: String { String(format: "%.6f, %.6f", latitude, longitude) }
    var gcj: Self { MapCoordinates.gcj02(fromWGS84: self) }
    var fromGCJ: Self {
        var result = self
        for _ in 0..<6 {
            let projected = result.gcj
            result.latitude += latitude - projected.latitude
            result.longitude += longitude - projected.longitude
        }
        return result
    }
}
