import MapKit
import Observation

/// 导入和历史记录只临时覆盖地图草稿。更换文件时保留最初的视野。
struct RoutePreview {
    enum Source { case file, history }
    private(set) var source: Source?
    private(set) var routes: [GPXRoute] = []
    private var previousRegion: MKCoordinateRegion?
    var segment = 0
    var selected: GPXRoute? { routes.indices.contains(segment) ? routes[segment] : nil }

    mutating func show(_ routes: [GPXRoute], from source: Source, region: MKCoordinateRegion?) {
        guard !routes.isEmpty else { return }
        if self.source == nil { previousRegion = region }
        self.source = source
        self.routes = routes
        segment = 0
    }

    mutating func dismiss() -> MKCoordinateRegion? {
        defer { self = RoutePreview() }
        return previousRegion
    }
}

@MainActor @Observable final class RoutePlanner {
    struct Stop: Identifiable {
        let id = UUID()
        let point: CLLocationCoordinate2D
    }

    private struct Leg: Hashable {
        let from: UUID
        let to: UUID
    }

    typealias Directions = (CLLocationCoordinate2D, CLLocationCoordinate2D, Bool) async throws -> [CLLocationCoordinate2D]
    private let directions: Directions
    private var paths: [Leg: [CLLocationCoordinate2D]] = [:]
    private var pending: Leg?
    private var task: Task<Void, Never>?
    private var offset = true
    private enum Edit {
        case added
        case removed(Stop, Int)
        case cleared([Stop])
    }
    private var edits: [Edit] = []
    var canUndo: Bool { !edits.isEmpty }
    private(set) var stops: [Stop] = []
    private(set) var route: GPXRoute?
    // 重算期间只保留上次的里程供界面显示，旧路线不能再用于模拟。
    private var lastMeters: Double?
    var displayMeters: Double? { route?.meters ?? (planning ? lastMeters : nil) }
    private(set) var error: String?
    var planning: Bool { pending != nil }

    init(directions: @escaping Directions = RoutePlanner.walk) {
        self.directions = directions
    }

    private var legs: [Leg] {
        zip(stops, stops.dropFirst()).map { Leg(from: $0.id, to: $1.id) }
    }

    var preview: [[CLLocationCoordinate2D]] { legs.compactMap { paths[$0] } }

    func add(_ point: CLLocationCoordinate2D, offset: Bool) {
        if let last = stops.last, MKMapPoint(last.point).distance(to: MKMapPoint(point)) < 1 { return }
        self.offset = offset
        edits.append(.added)
        stops.append(Stop(point: point))
        update()
    }

    func remove(_ id: UUID) {
        guard let index = stops.firstIndex(where: { $0.id == id }) else { return }
        edits.append(.removed(stops.remove(at: index), index))
        update()
    }

    func clear() {
        edits = [.cleared(stops)]
        stops.removeAll()
        update()
    }

    func undo() {
        guard let edit = edits.popLast() else { return }
        switch edit {
        case .added: stops.removeLast()
        case let .removed(stop, index): stops.insert(stop, at: index)
        case let .cleared(previous): stops = previous
        }
        update()
    }

    func retry() {
        if paths.count == legs.count { paths.removeAll() }
        update()
    }

    func changeOffset(_ value: Bool) {
        offset = value
        task?.cancel()
        pending = nil
        paths.removeAll()
        update()
    }

    // 连续选点时保留正在请求的路段，删除途经点时只补算新相邻的两点。
    private func update() {
        error = nil
        route = nil
        let ordered = legs
        let needed = Set(ordered)
        paths = paths.filter { needed.contains($0.key) }
        if let pending, needed.contains(pending) { return }
        task?.cancel()
        task = nil
        pending = nil
        guard !ordered.isEmpty else {
            lastMeters = nil
            return
        }
        guard let index = ordered.firstIndex(where: { paths[$0] == nil }) else {
            var points: [CLLocationCoordinate2D] = []
            for path in preview {
                if let last = points.last, let first = path.first {
                    let gap = MKMapPoint(last).distance(to: MKMapPoint(first))
                    guard gap < 10 else {
                        error = "途经点两侧的步道没有接上，请重新选择靠近道路的位置。"
                        return
                    }
                    if gap < 1 { points.removeLast() }
                }
                points.append(contentsOf: path)
            }
            let meters = zip(points, points.dropFirst()).reduce(0.0) {
                $0 + MKMapPoint($1.0).distance(to: MKMapPoint($1.1))
            }
            route = GPXRoute(name: String(format: "步行路线 · %.2f km", meters / 1000), points: points, meters: meters)
            lastMeters = meters
            return
        }
        let leg = ordered[index]
        let start = stops[index].point, end = stops[index + 1].point
        pending = leg
        task = Task { [directions, offset, weak self] in
            do {
                let points = try await directions(start, end, offset)
                guard !Task.isCancelled, let self else { return }
                guard let first = points.first, points.contains(where: { MKMapPoint(first).distance(to: MKMapPoint($0)) > 0 }) else {
                    throw Issue("无有效步行路线")
                }
                self.paths[leg] = points
                self.pending = nil
                self.task = nil
                self.update()
            } catch {
                guard !Task.isCancelled, let self else { return }
                self.pending = nil
                self.task = nil
                let number = (self.legs.firstIndex(of: leg) ?? index) + 1
                if let mapError = error as? MKError, mapError.code == .directionsNotFound || mapError.code == .placemarkNotFound {
                    self.error = "第 \(number) 段找不到步行路线，请在附近的道路上重新选点。"
                } else {
                    self.error = "第 \(number) 段步行路线规划失败，请检查网络或换个位置。"
                }
            }
        }
    }

    nonisolated static func walk(_ start: CLLocationCoordinate2D, _ end: CLLocationCoordinate2D,
                                        offset: Bool) async throws -> [CLLocationCoordinate2D] {
        func item(_ point: CLLocationCoordinate2D) -> MKMapItem {
            let p = offset ? point.gcj : point
            return MKMapItem(location: CLLocation(latitude: p.latitude, longitude: p.longitude), address: nil)
        }
        let request = MKDirections.Request()
        request.source = item(start)
        request.destination = item(end)
        request.transportType = .walking
        let result = try await MKDirections(request: request).calculate()
        guard let line = result.routes.first?.polyline else { return [] }
        return (0..<line.pointCount).map {
            let point = line.points()[$0].coordinate
            return offset ? point.fromGCJ : point
        }
    }
}
