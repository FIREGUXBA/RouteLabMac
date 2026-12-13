import SwiftUI

private enum AppManagementAccess {
    case checking, ready, needsSetup, unavailable

    // macOS has no public App Management status API. Resolve the read-only
    // preflight at runtime and keep manual setup available if it changes.
    private static let framework = dlopen("/System/Library/PrivateFrameworks/TCC.framework/TCC", RTLD_LAZY | RTLD_LOCAL)

    static func check() async -> Self {
        typealias Preflight = @convention(c) (CFString, CFDictionary?) -> Int32
        guard let framework,
              let symbol = dlsym(framework, "TCCAccessPreflight"),
              let service = dlsym(framework, "kTCCServiceSystemPolicyAppBundles") else { return .unavailable }
        let preflight = unsafeBitCast(symbol, to: Preflight.self)
        switch preflight(service.load(as: CFString.self), nil) {
        case 0: return .ready
        case 1, 2: return .needsSetup
        default: return .unavailable
        }
    }
}

private struct InfoButton: View {
    let title: String
    let details: String
    @State private var presented = false

    var body: some View {
        Button {
            presented.toggle()
        } label: {
            HStack(spacing: 4) {
                Image(systemName: "info.circle").frame(width: 18, height: 18)
            }.contentShape(Rectangle())
        }
        .buttonStyle(.plain).foregroundStyle(Color.accentColor)
        .accessibilityLabel("查看\(title)说明")
        .help("查看\(title)说明")
        .popover(isPresented: $presented) {
            VStack(alignment: .leading, spacing: 10) {
                Text(title).font(.headline)
                Text(details).lineSpacing(3).fixedSize(horizontal: false, vertical: true)
            }.textSelection(.enabled).padding(16).frame(width: 330, alignment: .leading)
        }
    }
}

struct SetupGuide: View {
    let session: Session
    var finish: (() -> Void)? = nil
    @State private var attempt = 0
    @State private var checking = true
    @State private var xcodeVersion = ""
    @State private var toolError = ""
    @State private var pairError: String?
    @State private var scanned = false
    @State private var appAccess = AppManagementAccess.checking
    @State private var frontApp = NSWorkspace.shared.frontmostApplication?.bundleIdentifier
    @State private var mac = MacLocation()

    var body: some View {
        VStack(alignment: .leading, spacing: 16) {
            if finish != nil {
                VStack(alignment: .leading, spacing: 5) {
                    Text("欢迎使用 RouteLabMac").font(.title.bold())
                    Text("在地图上选点或导入 GPX，向 iPhone 发送模拟位置。")
                        .foregroundStyle(.secondary)
                }
            }
            ScrollView {
                VStack(spacing: 8) {
                    appManagement
                    locationAccess
                    section("hammer", "检查 Xcode", details: "安装并打开完整的 Xcode，完成首次组件安装。在 Settings → Locations → Command Line Tools 中选择该版本，再点「重新检查」。") {
                        if checking {
                            HStack { ProgressView().controlSize(.small); Text("正在检查命令行工具…") }
                        } else if toolError.isEmpty {
                            Label("\(xcodeVersion) · 支持静态定位和轨迹定位", systemImage: "checkmark.circle.fill")
                                .foregroundStyle(.green)
                        } else {
                            Text(toolError).foregroundStyle(.orange)
                        }
                        HStack {
                            Spacer()
                            if let url = NSWorkspace.shared.urlForApplication(withBundleIdentifier: "com.apple.dt.Xcode") {
                                Button { NSWorkspace.shared.open(url) } label: { Label("打开 Xcode", systemImage: "hammer") }
                                    .buttonStyle(SecondaryAction())
                            } else {
                                Link(destination: URL(string: "https://apps.apple.com/app/id497799835")!) {
                                    Label("下载 Xcode", systemImage: "arrow.down.circle")
                                }.buttonStyle(SecondaryAction())
                            }
                            Button("重新检查") { attempt += 1 }.buttonStyle(SecondaryAction()).disabled(checking)
                        }
                    }
                    section("wifi", "本地网络访问", details: """
                    让 Mac 和 iPhone 连入同一 Wi-Fi。如系统询问是否允许访问本地网络，请点「允许」。没有提示时可直接继续。使用 USB 可跳过此步。

                    如果曾经拒绝，请在「隐私与安全」→「本地网络」中允许对应的应用，然后重新查找设备。
                    """) {
                        HStack {
                            Spacer()
                            Link("打开隐私与安全 ↗", destination: URL(string: "x-apple.systempreferences:com.apple.settings.PrivacySecurity.extension")!)
                                .buttonStyle(SecondaryAction())
                        }
                    }
                    section("iphone", "配对 iPhone", details: """
                    iOS 27 及以上可在 Device Hub 选「+」→ Pair Nearby Device。旧系统首次请用 USB，如 Mac 询问，请允许配件连接。

                    解锁手机并确认信任，在「设置」→「隐私与安全性」中开启开发者模式，然后点「查找设备」。
                    """) {
                        HStack {
                            Spacer()
                            Button("打开 Device Hub") { Task { pairError = await session.pair() } }
                                .buttonStyle(SecondaryAction())
                            Button("查找设备") { Task { await session.refresh(); scanned = true } }
                                .buttonStyle(SecondaryAction()).disabled(session.refreshing)
                            if session.refreshing { ProgressView().controlSize(.small) }
                        }
                        if let pairError { Text(pairError).foregroundStyle(.orange) }
                        if scanned || finish == nil { discoveryResult }
                    }
                }.padding(2)
            }
            if let finish {
                Divider()
                HStack {
                    Text("进入后自动查找设备。以后可在「设置 → 权限与配置」中查看。")
                        .font(.callout).foregroundStyle(.secondary)
                    Spacer()
                    Button("进入主界面", action: finish)
                        .buttonStyle(PrimaryAction())
                        .keyboardShortcut(.defaultAction)
                }
            }
        }
        .padding(finish == nil ? 16 : 24)
        .task(id: attempt) { await checkTools() }
        .onReceive(NSWorkspace.shared.notificationCenter.publisher(for: NSWorkspace.didActivateApplicationNotification)) { note in
            frontApp = (note.userInfo?[NSWorkspace.applicationUserInfoKey] as? NSRunningApplication)?.bundleIdentifier
        }
        .task(id: frontApp) {
            repeat {
                let access = await AppManagementAccess.check()
                guard !Task.isCancelled else { return }
                appAccess = access
                // Keep the visible card current while the user is in System Settings.
                guard frontApp == "com.apple.systempreferences", access != .unavailable else { return }
                try? await Task.sleep(for: .seconds(2))
            } while !Task.isCancelled
        }
    }

    private var locationAccess: some View {
        section("location.fill", "定位服务", details: """
        应用启动时会自动询问一次位置权限，并把地图移到 Mac 当前所在位置。拒绝后地图不会自动定位，可在这里重新开启。

        若列表中没有应用，请在「隐私与安全」→「定位服务」中确认 RouteLabMac 已勾选。Mac 通过 Wi-Fi 定位，无需 GPS。
        """) {
            if mac.loading {
                HStack { ProgressView().controlSize(.small); Text("正在获取位置…") }
            } else if let fix = mac.location {
                Label(String(format: "已定位 %.5f, %.5f", fix.coordinate.latitude, fix.coordinate.longitude), systemImage: "checkmark.circle.fill")
                    .foregroundStyle(.green)
            } else if mac.denied {
                Text("未允许使用位置，请到系统设置中开启。").foregroundStyle(.orange)
            } else {
                Text("尚未获取位置。").foregroundStyle(.secondary)
            }
            HStack {
                Spacer()
                Button("获取当前位置") { mac.request() }.buttonStyle(SecondaryAction()).disabled(mac.loading)
                if mac.denied {
                    Link("打开定位服务 ↗", destination: URL(string: "x-apple.systempreferences:com.apple.settings.PrivacySecurity.extension?Privacy_LocationServices")!)
                }
            }
        }
    }

    private var appManagement: some View {
        section("app.badge.checkmark", "App 管理", details: """
        在「隐私与安全」→「App 管理」中开启 RouteLabMac。这项权限允许更新或删除其他 Mac 应用，运行 Xcode 工具时系统可能要求授权。

        列表中没有应用时，点「+」添加当前版本。若更新后开关已开但仍未就绪，请移除旧条目后重新添加当前应用，并按提示重启。
        """) {
            switch appAccess {
            case .checking:
                HStack { ProgressView().controlSize(.small); Text("正在检查权限…") }
            case .ready:
                Label("已就绪", systemImage: "checkmark.circle.fill").foregroundStyle(.green)
            case .needsSetup, .unavailable:
                if appAccess == .unavailable {
                    Text("当前系统无法自动检查，请在系统设置中确认。").foregroundStyle(.secondary)
                }
                HStack {
                    Spacer()
                    Link("打开 App 管理 ↗", destination: URL(string: "x-apple.systempreferences:com.apple.settings.PrivacySecurity.extension?Privacy_AppBundles")!)
                        .buttonStyle(PrimaryAction())
                    Button("在访达中显示应用") {
                        NSWorkspace.shared.activateFileViewerSelecting([Bundle.main.bundleURL])
                    }.buttonStyle(SecondaryAction())
                }
            }
        }
    }

    private func section<Content: View>(_ icon: String, _ title: String, details: String,
                                        @ViewBuilder content: () -> Content) -> some View {
        GroupBox {
            HStack(alignment: .top, spacing: 10) {
                Image(systemName: icon).font(.title3).foregroundStyle(Color.accentColor).frame(width: 22)
                VStack(alignment: .leading, spacing: 6) {
                    HStack(spacing: 4) {
                        Text(title).font(.headline)
                        InfoButton(title: title, details: details)
                        Spacer()
                    }
                    content()
                }
            }.padding(2)
        }
    }

    @ViewBuilder private var discoveryResult: some View {
        if !session.discoveryError.isEmpty {
            Text(session.discoveryError).foregroundStyle(.orange)
        } else if let phone = session.phones.first(where: { $0.state == "connected" && $0.paired }) {
            Label("已连接 \(phone.name) · \(phone.transport)", systemImage: "checkmark.circle.fill").foregroundStyle(.green)
        } else if let phone = session.phones.first(where: \.reachable) {
            Text("已发现 \(phone.name) · \(phone.transport)，尚未确认连接。")
        } else if !session.refreshing {
            Text("未发现可连接的 iPhone")
                .foregroundStyle(.secondary)
        }
    }

    private func checkTools() async {
        checking = true
        defer { checking = false }
        var guidance = "请安装并打开完整的 Xcode，在 Settings → Locations → Command Line Tools 选择该版本。"
        do {
            let data = try await Tools.run(["xcodebuild", "-version"])
            xcodeVersion = String(decoding: data, as: UTF8.self).components(separatedBy: .newlines)[0]
            guidance = "打开 Xcode，接受许可并完成首次组件安装，然后重新检查。"
            try await Tools.run(["xcodebuild", "-checkFirstLaunchStatus"])
            guidance = "当前 Xcode 无法使用真机定位命令。请更新 Xcode 并检查 Command Line Tools 版本。"
            for command in ["coordinate", "route", "clear"] {
                try await Tools.run(["devicectl", "device", "simulate", "location", command, "--help"])
            }
            toolError = ""
        } catch {
            guard !Task.isCancelled else { return }
            toolError = guidance
        }
    }
}
