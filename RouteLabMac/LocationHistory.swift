import CoreLocation
import Foundation
import Observation

struct LocationEntry: Codable, Identifiable {
    struct Sample: Codable {
        let latitude: Double
        let longitude: Double
        let meters: Double
        var coordinate: CLLocationCoordinate2D { .init(latitude: latitude, longitude: longitude) }
    }

    var id = UUID()
    let device: String
    var sent = Date()
    var favorite = false
    var restoredAt: Date?
    let name: String
    let kmh: Double?
    let samples: [Sample]

    init(device: String, point: CLLocationCoordinate2D) {
        self.device = device
        name = String(format: "%.6f, %.6f", point.latitude, point.longitude)
        kmh = nil
        samples = [Sample(latitude: point.latitude, longitude: point.longitude, meters: 0)]
    }

    init(device: String, route: GPXRoute, speed: Double) {
        self.device = device
        name = route.name
        kmh = speed
        var previous: CLLocation?
        var meters = 0.0
        samples = route.points.map { p in
            let location = CLLocation(latitude: p.latitude, longitude: p.longitude)
            if let previous { meters += location.distance(from: previous) }
            previous = location
            return Sample(latitude: p.latitude, longitude: p.longitude, meters: meters)
        }
    }

    var duration: TimeInterval { guard let kmh else { return 0 }; return (samples.last?.meters ?? 0) * 3.6 / kmh }

    func position(at date: Date) -> CLLocationCoordinate2D {
        guard let kmh else { return samples[0].coordinate }
        let meters = max(0, date.timeIntervalSince(sent)) * kmh / 3.6
        var low = 0, high = samples.count
        while low < high {
            let mid = (low + high) / 2
            if samples[mid].meters <= meters { low = mid + 1 } else { high = mid }
        }
        guard low > 0, low < samples.count else { return samples[low == 0 ? 0 : low - 1].coordinate }
        let a = samples[low - 1], b = samples[low]
        let fraction = (meters - a.meters) / (b.meters - a.meters)
        var delta = b.longitude - a.longitude
        if abs(delta) > 180 { delta += delta > 0 ? -360 : 360 }
        var longitude = a.longitude + delta * fraction
        if abs(longitude) > 180 { longitude += longitude > 0 ? -360 : 360 }
        return .init(latitude: a.latitude + (b.latitude - a.latitude) * fraction, longitude: longitude)
    }
}

@MainActor @Observable final class LocationHistory {
    private let url: URL
    private(set) var entries: [LocationEntry] = []
    private(set) var error: String?
    private var readable = true

    init(url: URL = URL.applicationSupportDirectory.appendingPathComponent("com.routelab.mac/locations.plist")) {
        self.url = url
        guard FileManager.default.fileExists(atPath: url.path) else { return }
        do {
            entries = try PropertyListDecoder().decode([LocationEntry].self, from: Data(contentsOf: url))
                .filter { !$0.samples.isEmpty }
        } catch {
            readable = false
            self.error = "历史记录读取失败，新记录暂存于本次会话。"
        }
    }

    func record(_ entry: LocationEntry) {
        entries.insert(entry, at: 0)
        save()
    }

    func toggle(_ id: UUID) {
        guard let index = entries.firstIndex(where: { $0.id == id }) else { return }
        entries[index].favorite.toggle()
        save()
    }

    func remove(_ ids: Set<UUID>) {
        guard !ids.isEmpty else { return }
        entries.removeAll { ids.contains($0.id) }
        save()
    }

    func markRestored(device: String) {
        guard let index = entries.firstIndex(where: { $0.device == device }) else { return }
        entries[index].restoredAt = Date()
        save()
    }

    private func save() {
        guard readable else { return }
        do {
            try FileManager.default.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
            let encoder = PropertyListEncoder()
            encoder.outputFormat = .binary
            try encoder.encode(entries).write(to: url, options: .atomic)
            error = nil
        } catch { self.error = "未能保存定位历史，请检查本机存储空间。" }
    }
}
