import SwiftUI

struct SetupGuide: View {
    static let version = 2
    let session: Session
    let firstLaunch: Bool
    let finish: () -> Void
    @State private var attempt = 0
    @State private var checking = true
    @State private var xcodeVersion = ""
    @State private var toolError = ""
    @State private var pairError: String?
    @State private var scanned = false
    @State private var showDetails = false

    var body: some View {
        VStack(alignment: .leading, spacing: 16) {
            VStack(alignment: .leading, spacing: 5) {
                Text(firstLaunch ? "欢迎使用 RouteLabMac" : "权限与配置").font(.title.bold())
                Text("在 Mac 上选点，向 iPhone 发送模拟位置。无需开启 Mac 定位服务。")
                    .foregroundStyle(.secondary)
            }
            ScrollView {
                VStack(spacing: 12) {
                    section("app.badge.checkmark", "允许 App 管理", "Mac 系统权限") {
                        Text("打开「隐私与安全」→「App 管理」，开启 RouteLabMac 右侧的开关。这项权限允许更新或删除其他 Mac 应用，运行 Xcode 工具时系统可能要求授权。")
                        Text("如果列表里没有 RouteLabMac，点「+」添加当前运行的应用。按系统提示完成验证，如需重启，请重新打开 RouteLabMac。")
                            .foregroundStyle(.secondary)
                        HStack {
                            Link("打开 App 管理 ↗", destination: URL(string: "x-apple.systempreferences:com.apple.settings.PrivacySecurity.extension?Privacy_AppBundles")!)
                                .buttonStyle(.borderedProminent)
                            Button("在访达中显示应用") {
                                NSWorkspace.shared.activateFileViewerSelecting([Bundle.main.bundleURL])
                            }
                        }
                    }
                    section("hammer", "检查 Xcode", "真机操作必需") {
                        if checking {
                            HStack { ProgressView().controlSize(.small); Text("正在检查命令行工具…") }
                        } else if toolError.isEmpty {
                            Label("\(xcodeVersion) · 支持设置和清除模拟定位", systemImage: "checkmark.circle.fill")
                                .foregroundStyle(.green)
                        } else {
                            Text(toolError).foregroundStyle(.orange)
                        }
                        HStack {
                            if let url = NSWorkspace.shared.urlForApplication(withBundleIdentifier: "com.apple.dt.Xcode") {
                                Button("打开 Xcode") { NSWorkspace.shared.open(url) }
                            } else {
                                Link("下载 Xcode", destination: URL(string: "https://apps.apple.com/app/id497799835")!)
                            }
                            Button("重新检查") { attempt += 1 }.disabled(checking)
                        }
                    }
                    section("wifi", "允许本地网络访问", "Wi-Fi 连接") {
                        Text("让 Mac 和 iPhone 连入同一 Wi-Fi。发现或连接设备时，如系统询问是否允许访问本地网络，请点「允许」。使用 USB 可跳过此步。")
                        Text("曾经拒绝过？打开「隐私与安全」→「本地网络」，允许对应的应用后重新查找。未出现提示时可直接继续。")
                            .foregroundStyle(.secondary)
                        Link("打开隐私与安全 ↗", destination: URL(string: "x-apple.systempreferences:com.apple.settings.PrivacySecurity.extension")!)
                    }
                    section("iphone", "配对 iPhone", "首次连接") {
                        Text("iOS 27 及以上可在 Device Hub 选「+」→ Pair Nearby Device。旧系统首次请用 USB，如 Mac 询问，请允许配件连接。解锁手机并确认信任，在「设置」→「隐私与安全性」中开启开发者模式。")
                        HStack {
                            Button("打开 Device Hub") { Task { pairError = await session.pair() } }
                            Button("查找设备") { Task { await session.refresh(); scanned = true } }
                                .disabled(session.refreshing)
                            if session.refreshing { ProgressView().controlSize(.small) }
                        }
                        if let pairError { Text(pairError).foregroundStyle(.orange) }
                        if scanned || !firstLaunch { discoveryResult }
                    }
                    DisclosureGroup("调试签名、文件访问与手机定位（可选）", isExpanded: $showDetails) {
                        VStack(alignment: .leading, spacing: 8) {
                            Text("构建 iOS 应用前，在 Xcode 登录开发账号，并在 RouteLabMac 设置中核对 Team ID 和 Bundle ID。签名时，系统可能询问是否允许 codesign 使用钥匙串中的签名私钥。")
                            Text("使用随包工程无需额外文件权限。选择桌面或文稿中的自定义工程时，如有提示，请允许访问工程所在文件夹。")
                            Text("要查看实测坐标，请在 iPhone 上允许 RouteLab 在使用 App 期间访问位置。仅发送模拟位置可跳过。")
                        }.padding(.top, 6).foregroundStyle(.secondary)
                    }.padding(.horizontal, 4)
                }.padding(2)
            }
            Divider()
            HStack {
                Text(firstLaunch ? "进入后自动查找设备。可从工具栏「权限与配置」再次打开。" : "检查和查找设备不会改变手机定位。")
                    .font(.callout).foregroundStyle(.secondary)
                Spacer()
                Button(firstLaunch ? "进入主界面" : "完成", action: finish)
                    .keyboardShortcut(.defaultAction).controlSize(.large)
            }
        }
        .padding(24).frame(width: 620, height: 620)
        .task(id: attempt) { await checkTools() }
    }

    private func section<Content: View>(_ icon: String, _ title: String, _ hint: String,
                                        @ViewBuilder content: () -> Content) -> some View {
        GroupBox {
            HStack(alignment: .top, spacing: 12) {
                Image(systemName: icon).font(.title2).foregroundStyle(Color.accentColor).frame(width: 26)
                VStack(alignment: .leading, spacing: 8) {
                    HStack { Text(title).font(.headline); Spacer(); Text(hint).font(.caption).foregroundStyle(.secondary) }
                    content()
                }
            }.padding(8)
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
            Text("未发现可连接的已配对 iPhone。请检查配对、网络或 USB 连接后重试。")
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
            for command in ["coordinate", "clear"] {
                try await Tools.run(["devicectl", "device", "simulate", "location", command, "--help"])
            }
            toolError = ""
        } catch {
            guard !Task.isCancelled else { return }
            toolError = guidance
            session.log(error.localizedDescription)
        }
    }
}
