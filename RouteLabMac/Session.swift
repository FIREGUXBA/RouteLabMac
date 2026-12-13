import AppKit
import CoreLocation
import Observation

@MainActor @Observable final class Session {
    var phones: [Phone] = []
    var selected: String?
    var phone: Phone? { phones.first { $0.id == selected } }
    var refreshing = false
    var discoveryError = ""
    var busy = false
    var closing = false
    var status = ""
    var target: CLLocation?
    var logs: [String] = []
    var pending = Set(UserDefaults.standard.stringArray(forKey: "pending") ?? []) {
        didSet { UserDefaults.standard.set(Array(pending), forKey: "pending") }
    }
    var needsClear: Bool { selected.map(pending.contains) == true && target == nil }
    var canSend: Bool { phone?.reachable == true && !busy && !closing }
    typealias LocationCommand = ([String]) async throws -> Void
    private let send: LocationCommand

    init(send: @escaping LocationCommand = { args in try await Tools.run(args) }) {
        self.send = send
    }

    func log(_ text: String) {
        guard !text.isEmpty else { return }
        logs.append(String(text.prefix(1800)))
        if logs.count > 400 { logs.removeFirst(logs.count - 400) }
    }

    func refresh() async {
        guard !refreshing, !closing else { return }
        refreshing = true
        defer { refreshing = false }
        do {
            let data = try await Tools.run(["devicectl", "list", "devices", "-q", "-t", "8", "-j", "-"])
            let list = try Phone.parse(data)
            let previous = phone
            phones = list
            discoveryError = ""
            if selected == nil {
                selected = list.first { pending.contains($0.id) }?.id ?? list.first(where: \.reachable)?.id
            }
            if let previous, phone == nil, pending.contains(previous.id) {
                phones.append(Phone(id: previous.id, name: previous.name, version: previous.version,
                                    transport: previous.transport, state: "unavailable", paired: true))
            }
            let disconnected = previous?.state == "connected" && phone?.state == "disconnected"
            if (phone?.reachable != true || disconnected) && !busy && !closing {
                if target != nil { target = nil; status = "设备断开，定位状态未知" }
            }
        } catch {
            discoveryError = "设备刷新失败，请检查 Xcode 和 xcode-select。"
            if !Task.isCancelled { log(error.localizedDescription) }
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
            log(error.localizedDescription)
            return "无法打开 Device Hub，请在 Xcode 的 Open Developer Tool 菜单中打开。"
        }
    }

    func locate(_ point: CLLocationCoordinate2D?) async {
        guard let id = selected, !busy, point == nil || (canSend && !needsClear) else { return }
        busy = true
        defer { busy = false }
        var args = ["devicectl", "device", "simulate", "location", point == nil ? "clear" : "coordinate", "--device", id, "-t", "15"]
        if let point {
            guard CLLocationCoordinate2DIsValid(point) else { return }
            args += ["--latitude", String(point.latitude), "--longitude", String(point.longitude)]
            pending.insert(id) // Survives an interrupted command or an unexpected quit.
        }
        target = nil
        status = point == nil ? "清除中…" : "发送中…"
        do {
            try await send(args)
            if let point {
                target = CLLocation(latitude: point.latitude, longitude: point.longitude)
                log("定位命令已成功")
            } else {
                pending.remove(id)
                log("清除命令已成功")
            }
            status = ""
        } catch {
            status = "命令失败，设备状态未知"
            log(error.localizedDescription)
        }
    }

    func switchTo(_ id: String) async {
        guard id != selected, !busy, !closing else { return }
        closing = true
        defer { closing = false }
        await cleanup()
        selected = id
        status = ""
    }

    func cleanup() async {
        while busy { try? await Task.sleep(for: .milliseconds(100)) }
        if target != nil { await locate(nil) }
        if needsClear { log("\(phone?.name ?? "iPhone") 尚未确认清除，重连后请检查。") }
    }
}
