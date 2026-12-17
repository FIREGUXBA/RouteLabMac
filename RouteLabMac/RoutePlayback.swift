import CoreLocation
import Foundation

struct RoutePlayback: Codable, Equatable {
    enum Mode: String, Codable { case constant, original }

    var mode: Mode = .constant
    var kmh = 10.0
    var multiplier = 1.0
    var sampleInterval = 1.0

    func duration(_ route: GPXRoute) -> TimeInterval? {
        guard route.points.count > 1, route.meters > 0 else { return nil }
        let seconds: Double
        switch mode {
        case .constant:
            seconds = route.meters * 3.6 / kmh
        case .original:
            switch route.timing {
            case .recorded(let times) where times.count == route.points.count:
                seconds = (times.last ?? 0) / multiplier
            case .missing:
                seconds = Double(route.points.count - 1) * sampleInterval / multiplier
            default: return nil
            }
        }
        return seconds.isFinite && seconds > 0 ? seconds : nil
    }

    func elapsed(index: Int, meters: Double, timing: GPXRoute.Timing?) -> TimeInterval {
        if mode == .original {
            if case let .recorded(times) = timing, times.indices.contains(index) {
                return times[index] / multiplier
            }
            return Double(index) * sampleInterval / multiplier
        }
        return meters * 3.6 / kmh
    }

    // 播放与历史预览共用同一条时间轴。配速模式跳过零距离段，原始节奏保留停留。
    static func position(at time: TimeInterval, count: Int,
                         elapsed: (Int) -> TimeInterval,
                         point: (Int) -> CLLocationCoordinate2D) -> CLLocationCoordinate2D {
        if time <= 0 { return point(0) }
        var low = 0, high = count
        while low < high {
            let mid = (low + high) / 2
            if elapsed(mid) <= time { low = mid + 1 } else { high = mid }
        }
        guard low > 0, low < count else { return point(low == 0 ? 0 : count - 1) }
        let start = elapsed(low - 1)
        let fraction = (time - start) / (elapsed(low) - start)
        let a = point(low - 1), b = point(low)
        var delta = b.longitude - a.longitude
        if abs(delta) > 180 { delta += delta > 0 ? -360 : 360 }
        var longitude = a.longitude + delta * fraction
        if abs(longitude) > 180 { longitude += longitude > 0 ? -360 : 360 }
        return .init(latitude: a.latitude + (b.latitude - a.latitude) * fraction, longitude: longitude)
    }
}

struct PlaybackPlan {
    let points: [CLLocationCoordinate2D]
    let interval: TimeInterval
    let speed: Double

    init(route: GPXRoute, playback: RoutePlayback) throws {
        guard let duration = playback.duration(route), duration >= 0.1 else {
            throw Issue("轨迹时长无效或太短，请检查配速和时间戳。")
        }
        // 地图规划沿用原来的发送方式。
        guard route.timing != nil else {
            points = route.points
            interval = 1
            speed = playback.kmh / 3.6
            return
        }
        let distances = GPXRoute.distances(route.points)
        let times = distances.indices.map { playback.elapsed(index: $0, meters: distances[$0], timing: route.timing) }
        // 每个航段的尾数也会占一个完整更新周期。按相同时间步长取点，
        // 并保证每段在一次更新内走完，避免密集 GPX 逐段累积额外耗时。
        var steps = max(1, duration.rounded())
        if playback.mode == .original {
            let spacing = duration / Double(times.count - 1)
            if spacing >= 0.2 && spacing <= 1.25 && times.indices.allSatisfy({ abs(times[$0] - Double($0) * spacing) < 0.001 }) {
                steps = Double(times.count - 1)
            }
        }
        while true {
            guard steps <= 100_000 else { throw Issue("轨迹播放点过多，请缩短轨迹或提高播放速度。") }
            let tick = duration / steps
            let samples = (0...Int(steps)).map { i in
                if i == Int(steps) { return route.points[route.points.count - 1] }
                return RoutePlayback.position(at: Double(i) * tick, count: route.points.count,
                                              elapsed: { times[$0] }, point: { route.points[$0] })
            }
            let lengths = GPXRoute.distances(samples)
            // 急转弯会被采样弦截短，必要时加密并复核总距离。
            if (lengths.last ?? 0) < route.meters * 0.995 && tick >= 0.4 {
                steps *= 2
                continue
            }
            guard (lengths.last ?? 0) >= route.meters * 0.98 else {
                throw Issue("当前节奏下轨迹转弯过密，缩短距离过多，请降低速度或倍率。")
            }
            let maxStep = zip(lengths, lengths.dropFirst()).reduce(0.0) { max($0, $1.1 - $1.0) }
            points = samples
            interval = tick
            // 真机段长计算与 CLLocation 略有差异，留 1% 余量。实际节奏由位置和间隔决定。
            speed = maxStep / tick * 1.01
            return
        }
    }

    func configuration() throws -> Data {
        try JSONSerialization.data(withJSONObject: [
            "mode": "interval", "interval": interval, "speed": speed,
            "waypoints": points.map { ["latitude": $0.latitude, "longitude": $0.longitude] }
        ])
    }
}
