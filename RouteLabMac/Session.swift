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
    var status = "尚未发送定位"
    var target: CLLocation?
    var fix: Fix?
    var stage = "未运行"
    var logs: [String] = []
    var debug: Task<Void, Never>?
    var pending = Set(UserDefaults.standard.stringArray(forKey: "pending") ?? []) {
        didSet { UserDefaults.standard.set(Array(pending), forKey: "pending") }
    }
    var needsClear: Bool { selected.map(pending.contains) == true && target == nil }
    var canSend: Bool { phone?.reachable == true && !busy && !closing }
    private var activeSince = Date.distantPast
    private var generation = UUID()
    typealias LocationCommand = ([String]) async throws -> Void
    private let send: LocationCommand
    typealias CheckInstall = (String, String) async throws -> Bool
    private let installed: CheckInstall
    private var installation: Task<String, Error>?

    init(installed: @escaping CheckInstall = Probe.installed, send: @escaping LocationCommand = { args in try await Tools.run(args) }) {
        self.installed = installed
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
                debug?.cancel()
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

    func apply(_ point: CLLocationCoordinate2D, probe: Probe, confirm: (String) -> Bool) async {
        guard let device = phone, canSend, !needsClear else { return }
        busy = true
        defer { busy = false; installation = nil }
        status = "正在检查手机上的 RouteLab…"
        do {
            let identifier = try probe.identifier()
            if try await !installed(device.id, identifier) {
                guard !closing, selected == device.id else { return }
                guard debug == nil else { status = "请等待调试结束后重试"; return }
                guard confirm(device.name) else { status = "已取消，本次未更改定位"; return }
                status = "正在构建并安装 RouteLab…"
                let task = Task { [self] in
                    try await install(probe, on: device.id) { [weak self] line in
                        Task { @MainActor in self?.log(line) }
                    }
                }
                installation = task
                guard try await task.value == identifier, try await installed(device.id, identifier) else {
                    throw Issue("未确认安装成功，请核对 Bundle ID。")
                }
            }
        } catch {
            log(error.localizedDescription)
            status = installation == nil ? "无法检查 RouteLab，请解锁手机并检查连接后重试。详细原因见控制台。" : "未确认安装成功，请检查签名设置和控制台后重试"
            return
        }
        guard !closing, selected == device.id, phone?.reachable == true else { status = "手机已断开，请重新连接"; return }
        busy = false
        await locate(point)
    }

    func clear() async { await locate(nil) }

    private func locate(_ point: CLLocationCoordinate2D?) async {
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
        fix = nil
        activeSince = Date()
        status = point == nil ? "清除中…" : "发送中…"
        do {
            try await send(args)
            if let point {
                target = CLLocation(latitude: point.latitude, longitude: point.longitude)
                status = "定位命令已成功"
            } else {
                pending.remove(id)
                status = "清除命令已成功"
            }
            log(status)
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
        fix = nil
        status = "尚未发送定位"
        stage = "未运行"
    }

    func cleanup() async {
        installation?.cancel()
        while busy { try? await Task.sleep(for: .milliseconds(100)) }
        if target != nil { await locate(nil) }
        if needsClear { log("\(phone?.name ?? "iPhone") 尚未确认清除，重连后请检查。") }
        debug?.cancel()
        await debug?.value
    }

    private func install(_ probe: Probe, on id: String, stream: @escaping Tools.Output) async throws -> String {
        let app = try await Tools.build(id: id, team: probe.team, bundle: probe.bundle, custom: probe.project, stream: stream)
        guard let identifier = Bundle(url: app)?.bundleIdentifier else { throw Issue("无法读取构建产物的 Bundle ID") }
        try await Tools.run(["devicectl", "device", "install", "app", "--device", id, "-t", "90", app.path], stream: stream)
        return identifier
    }

    func start(_ probe: Probe) {
        guard let id = selected, canSend, debug == nil else { return }
        let token = UUID()
        generation = token
        fix = nil
        let stream: Tools.Output = { [weak self] line in
            Task { @MainActor [weak self] in
                guard let self, generation == token, debug != nil else { return }
                if let sample = Fix(line) {
                    if sample.date >= activeSince && sample.date >= (fix?.date ?? .distantPast) {
                        fix = sample
                        stage = "接收定位中"
                    }
                } else { log(line) }
            }
        }
        debug = Task {
            defer { debug = nil }
            do {
                stage = "构建并安装中…"
                let identifier = try await install(probe, on: id, stream: stream)
                stage = "启动并等待定位授权…"
                try await Tools.run(["devicectl", "device", "process", "launch", "--device", id, "--terminate-existing",
                                     "--console", identifier, "--", "--route-probe"], stream: stream)
                stage = "进程已退出"
            } catch is CancellationError { stage = "已停止调试" }
            catch { stage = "调试失败，请查看控制台"; log(error.localizedDescription) }
        }
    }
}
