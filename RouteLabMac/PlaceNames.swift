import AppKit
import CoreLocation
import MapKit
import Observation

/// 逆地理编码缓存：为定位记录提供最近的地名和图标。
@MainActor @Observable final class PlaceNames {
    struct Place: Codable {
        var name: String
        var symbol: String
    }

    private let url: URL
    private var places: [String: Place] = [:]
    private var attempts: [String: Int] = [:]
    private var queued: Set<String> = []
    private var queue: [(key: String, coordinate: CLLocationCoordinate2D)] = []
    private var working = false

    init(url: URL = URL.applicationSupportDirectory.appendingPathComponent("com.routelab.mac/placenames.json")) {
        self.url = url
        guard let data = try? Data(contentsOf: url),
              let decoded = try? JSONDecoder().decode([String: Place].self, from: data) else { return }
        places = decoded
    }

    func place(for coordinate: CLLocationCoordinate2D) -> Place? { places[key(coordinate)] }

    /// 记录出现在列表里时调用；同一个坐标只查一次，失败最多重试两次。
    func resolve(_ coordinate: CLLocationCoordinate2D) {
        let key = key(coordinate)
        guard places[key] == nil, !queued.contains(key), attempts[key, default: 0] < 2 else { return }
        queued.insert(key)
        queue.append((key, coordinate))
        Task { await drain() }
    }

    private func key(_ coordinate: CLLocationCoordinate2D) -> String {
        String(format: "%.4f,%.4f", coordinate.latitude, coordinate.longitude)
    }

    /// 一次只发一个请求，避免并发被限流。
    private func drain() async {
        guard !working else { return }
        working = true
        defer { working = false }
        while !queue.isEmpty {
            let next = queue.removeFirst()
            queued.remove(next.key)
            await lookup(next.key, next.coordinate)
            try? await Task.sleep(for: .milliseconds(200))
        }
    }

    private func lookup(_ key: String, _ coordinate: CLLocationCoordinate2D) async {
        attempts[key, default: 0] += 1
        // Apple 地图在中国大陆使用 GCJ-02，查询前先换算，否则会落到几百米外的地点。
        let query = coordinate.gcj
        guard let request = MKReverseGeocodingRequest(
            location: CLLocation(latitude: query.latitude, longitude: query.longitude)) else { return }
        request.preferredLocale = Locale(identifier: "zh_Hans_CN")
        do {
            let items = try await withCheckedThrowingContinuation { (continuation: CheckedContinuation<[MKMapItem], Error>) in
                request.getMapItems { items, error in
                    if let error { continuation.resume(throwing: error) }
                    else { continuation.resume(returning: items ?? []) }
                }
            }
            guard let item = items.first else { return }
            let name = item.name?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
            let address = item.address?.shortAddress?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
            let title = name.isEmpty ? address : name
            guard !title.isEmpty else { return }
            places[key] = Place(name: title, symbol: Self.symbol(for: item.pointOfInterestCategory))
            save()
        } catch { }
    }

    private func save() {
        guard let data = try? JSONEncoder().encode(places) else { return }
        try? FileManager.default.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
        try? data.write(to: url, options: .atomic)
    }

    private static func symbol(for category: MKPointOfInterestCategory?) -> String {
        guard let category, let candidate = symbols[category],
              NSImage(systemSymbolName: candidate, accessibilityDescription: nil) != nil else { return "mappin" }
        return candidate
    }

    private static let symbols: [MKPointOfInterestCategory: String] = [
        .restaurant: "fork.knife",
        .cafe: "cup.and.saucer.fill",
        .bakery: "birthday.cake.fill",
        .brewery: "mug.fill",
        .nightlife: "music.note",
        .store: "bag.fill",
        .foodMarket: "cart.fill",
        .gasStation: "fuelpump.fill",
        .parking: "parkingsign.circle.fill",
        .carRental: "car.fill",
        .school: "graduationcap.fill",
        .library: "books.vertical.fill",
        .museum: "building.columns.fill",
        .theater: "theatermasks.fill",
        .movieTheater: "film.fill",
        .musicVenue: "music.mic",
        .stadium: "sportscourt.fill",
        .fitnessCenter: "dumbbell.fill",
        .swimming: "figure.pool.swim",
        .tennis: "tennisball.fill",
        .golf: "figure.golf",
        .bowling: "figure.bowling",
        .skating: "figure.skating",
        .skiing: "figure.skiing.downhill",
        .hiking: "figure.hiking",
        .fishing: "figure.fishing",
        .park: "tree.fill",
        .nationalPark: "mountain.2.fill",
        .beach: "beach.umbrella.fill",
        .campground: "tent.fill",
        .aquarium: "fish.fill",
        .landmark: "flag.fill",
        .castle: "building.2.fill",
        .amusementPark: "ferriswheel",
        .hotel: "bed.double.fill",
        .hospital: "cross.case.fill",
        .pharmacy: "pills.fill",
        .bank: "banknote.fill",
        .atm: "creditcard.fill",
        .postOffice: "envelope.fill",
        .mailbox: "mail.fill",
        .police: "shield.lefthalf.filled",
        .fireStation: "flame.fill",
        .laundry: "washer.fill",
        .beauty: "scissors",
        .spa: "sparkles",
        .publicTransport: "bus.fill",
        .airport: "airplane",
        .marina: "sailboat.fill",
        .conventionCenter: "person.3.fill"
    ]
}
