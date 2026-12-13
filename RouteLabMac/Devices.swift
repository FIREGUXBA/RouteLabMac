import Foundation
import CoreLocation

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

extension CLLocationCoordinate2D {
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
