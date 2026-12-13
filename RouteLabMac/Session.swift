import AppKit
import CoreLocation
import Observation

@MainActor @Observable final class Session {
    var phones: [Phone] = []
    var selected: String?
    var phone: Phone? { phones.first { $0.id == selected } }
    var refreshing = false
    var discoveryError = ""
    enum Command: String { case coordinate, route, clear }
    private(set) var pendingCommand: Command?
    var busy: Bool { pendingCommand != nil }
    var status = ""
    let history: LocationHistory
    var latest: LocationEntry? {
        guard let entry = history.entries.first(where: { $0.device == selected }), entry.restoredAt == nil else { return nil }
        return entry
    }
    var target: CLLocation?
    private(set) var activeRoute: UUID?
    private var simulating: Bool { target != nil || activeRoute != nil }
    var canSend: Bool { phone?.reachable == true && !busy }
    typealias LocationCommand = ([String]) async throws -> Void
    private let send: LocationCommand

    init(history: LocationHistory? = nil, send: @escaping LocationCommand = { args in try await Tools.run(args) }) {
        self.history = history ?? LocationHistory()
        self.send = send
    }

    func refresh() async {
        guard !refreshing else { return }
        refreshing = true
        defer { refreshing = false }
        do {
            let data = try await Tools.run(["devicectl", "list", "devices", "-q", "-t", "8", "-j", "-"])
            let list = try Phone.parse(data)
            let previous = phone
            phones = list
            discoveryError = ""
            if selected == nil {
                selected = list.first(where: \.reachable)?.id
            }
            let disconnected = previous?.state == "connected" && phone?.state == "disconnected"
            if (phone?.reachable != true || disconnected) && !busy {
                if simulating { target = nil; activeRoute = nil; status = "设备断开，定位状态未知" }
            }
        } catch {
            discoveryError = "设备刷新失败，请检查 Xcode 和 xcode-select。"
        }
    }

    @discardableResult func pair() async -> String? {
        do {
            let path = try await Tools.run(["--find", "xcodebuild"])
            var url = URL(fileURLWithPath: String(decoding: path, as: UTF8.self).trimmingCharacters(in: .whitespacesAndNewlines))
            for _ in 0..<4 { url.deleteLastPathComponent() }
            if !NSWorkspace.shared.open(url.appendingPathComponent("Applications/DeviceHub.app")) {
                throw Issue("请从 Xcode 的 Open Developer Tool 菜单打开 Device Hub。")
            }
            return nil
        } catch {
            return "无法打开 Device Hub，请在 Xcode 的 Open Developer Tool 菜单中打开。"
        }
    }

    func locate(_ point: CLLocationCoordinate2D) async {
        guard CLLocationCoordinate2DIsValid(point) else { return }
        await simulate(.coordinate, ["--latitude", String(point.latitude), "--longitude", String(point.longitude)], point: point)
    }

    func play(_ route: GPXRoute, kmh: Double) async {
        let url = FileManager.default.temporaryDirectory.appendingPathComponent("\(UUID().uuidString).json")
        defer { try? FileManager.default.removeItem(at: url) }
        do {
            try route.configuration(kmh: kmh).write(to: url, options: .atomic)
            await simulate(.route, ["--route-file", url.path], track: (route, kmh))
        } catch { status = error.localizedDescription }
    }

    func restoreLocation() async {
        await simulate(.clear, [])
    }

    private func simulate(_ command: Command, _ options: [String], point: CLLocationCoordinate2D? = nil, track: (GPXRoute, Double)? = nil) async {
        guard let id = selected, canSend else { return }
        pendingCommand = command
        defer { pendingCommand = nil }
        let args = ["devicectl", "device", "simulate", "location", command.rawValue, "--device", id, "-t", "15"] + options
        status = command == .route ? "发送中…" : ""
        do {
            try await send(args)
            target = nil
            activeRoute = nil
            if let point {
                target = CLLocation(latitude: point.latitude, longitude: point.longitude)
                history.record(LocationEntry(device: id, point: point))
            } else if let (route, speed) = track {
                activeRoute = route.id
                history.record(LocationEntry(device: id, route: route, speed: speed))
            } else if command == .clear {
                history.markRestored(device: id)
            }
            status = ""
        } catch {
            status = "命令失败，设备状态未知。\n\(error.localizedDescription.prefix(200))"
        }
    }

    func switchTo(_ id: String) {
        guard id != selected, !busy else { return }
        selected = id
        target = nil
        activeRoute = nil
        status = ""
    }
}
