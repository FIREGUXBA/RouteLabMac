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
    // 旧记录没有这两个字段，沿用保存的匀速设置。
    var timing: GPXRoute.Timing?
    var playback: RoutePlayback?

    init(device: String, point: CLLocationCoordinate2D) {
        self.device = device
        name = String(format: "%.6f, %.6f", point.latitude, point.longitude)
        kmh = nil
        samples = [Sample(latitude: point.latitude, longitude: point.longitude, meters: 0)]
    }

    init(device: String, route: GPXRoute, playback: RoutePlayback) {
        self.device = device
        name = route.name
        timing = route.timing
        self.playback = playback
        if playback.mode == .original, let seconds = playback.duration(route) {
            kmh = route.meters * 3.6 / seconds
        } else {
            kmh = playback.kmh
        }
        samples = zip(route.points, GPXRoute.distances(route.points)).map { point, meters in
            Sample(latitude: point.latitude, longitude: point.longitude, meters: meters)
        }
    }

    var savedRoute: GPXRoute? {
        guard kmh != nil, samples.count > 1, let last = samples.last else { return nil }
        let source = timing ?? (name.lowercased().hasSuffix(".gpx") ? .missing : nil)
        return GPXRoute(name: name, points: samples.map(\.coordinate), meters: last.meters, timing: source)
    }

    var settings: RoutePlayback { playback ?? RoutePlayback(kmh: kmh ?? 10) }

    var duration: TimeInterval {
        guard kmh != nil, let last = samples.last else { return 0 }
        return settings.elapsed(index: samples.count - 1, meters: last.meters, timing: timing)
    }

    func position(at date: Date) -> CLLocationCoordinate2D {
        guard kmh != nil else { return samples[0].coordinate }
        let config = settings
        return RoutePlayback.position(at: date.timeIntervalSince(sent), count: samples.count,
                                      elapsed: { config.elapsed(index: $0, meters: samples[$0].meters, timing: timing) },
                                      point: { samples[$0].coordinate })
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
