import SwiftUI

struct GitHubRelease: Decodable {
    let tag_name: String
    let body: String?
    let prerelease: Bool
    let draft: Bool

    func newer(than current: String) throws -> Bool {
        func parts(_ version: String) throws -> [Int] {
            let text = version.lowercased().hasPrefix("v") ? String(version.dropFirst()) : version
            let fields = text.split(separator: ".", omittingEmptySubsequences: false)
            guard (1...3).contains(fields.count) else { throw Issue("无法识别版本号 \(version)") }
            return try fields.map { field in
                guard let n = Int(field), n >= 0 else { throw Issue("无法识别版本号 \(version)") }
                return n
            } + Array(repeating: 0, count: 3 - fields.count)
        }
        guard !draft && !prerelease else { return false }
        return try parts(current).lexicographicallyPrecedes(parts(tag_name))
    }
}

@MainActor @Observable final class ReleaseUpdates {
    static let page = URL(string: "https://github.com/FIREGUXBA/RouteLabMac/releases")!
    let current = Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String ?? "1.0"
    var automatic = UserDefaults.standard.object(forKey: "autoUpdates") as? Bool ?? true {
        didSet { UserDefaults.standard.set(automatic, forKey: "autoUpdates") }
    }
    var checking = false
    var status = ""

    func monitor() async {
        while automatic && !Task.isCancelled {
            await check(manual: false)
            do { try await Task.sleep(for: .seconds(21600)) } catch { return }
        }
    }

    func check(manual: Bool) async {
        guard !checking else { return }
        checking = true
        defer { checking = false }
        do {
            let url = URL(string: "https://api.github.com/repos/FIREGUXBA/RouteLabMac/releases/latest")!
            let (data, response) = try await URLSession.shared.data(for: URLRequest(url: url, cachePolicy: .reloadIgnoringLocalCacheData, timeoutInterval: 15))
            try Task.checkCancellation()
            switch (response as? HTTPURLResponse)?.statusCode {
            case 404: status = "暂未找到公开正式版"; return
            case 200: break
            default: throw Issue("GitHub 暂时不可用，请稍后重试。")
            }
            let release = try JSONDecoder().decode(GitHubRelease.self, from: data)
            guard try release.newer(than: current) else { status = "已是最新版本"; return }
            let tag = release.tag_name
            status = "有新版本 \(tag)"
            guard manual || UserDefaults.standard.string(forKey: "notifiedRelease") != tag else { return }
            let alert = NSAlert()
            alert.messageText = "RouteLabMac \(tag) 已发布"
            alert.informativeText = "当前版本 \(current)"
            alert.addButton(withTitle: "前往 GitHub 下载")
            alert.addButton(withTitle: "稍后")
            let body = release.body ?? ""
            if !body.isEmpty {
                let notes = NSHostingView(rootView: ReleaseNotes(text: body).frame(width: 460, height: 300))
                notes.frame = NSRect(x: 0, y: 0, width: 460, height: 300)
                alert.accessoryView = notes
            }
            if alert.runModal() == .alertFirstButtonReturn {
                NSWorkspace.shared.open(Self.page.appendingPathComponent("tag").appendingPathComponent(tag))
            }
            UserDefaults.standard.set(tag, forKey: "notifiedRelease")
        } catch {
            if !Task.isCancelled { status = "检查失败，\(error.localizedDescription)" }
        }
    }
}

struct UpdateSettings: View {
    @Environment(ReleaseUpdates.self) private var updates
    var body: some View {
        @Bindable var updates = updates
        Section("软件更新") {
            Toggle("自动检查 GitHub 正式版", isOn: $updates.automatic)
            HStack {
                Text("当前版本 \(updates.current)")
                Spacer()
                Link("发布记录", destination: ReleaseUpdates.page)
                Button(updates.checking ? "检查中…" : "检查更新") {
                    Task { await updates.check(manual: true) }
                }.buttonStyle(SecondaryAction()).disabled(updates.checking)
            }
            if !updates.status.isEmpty { Text(updates.status).foregroundStyle(.secondary) }
        }
    }
}

/// 更新说明：按行解析标题和列表，行内用 Markdown 渲染加粗、代码和链接，内容可上下滚动。
private struct ReleaseNotes: View {
    let text: String

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 6) {
                ForEach(Array(text.components(separatedBy: .newlines).enumerated()), id: \.offset) { _, line in
                    row(line)
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(.vertical, 2).padding(.trailing, 10)
        }
        .environment(\.openURL, OpenURLAction { url in
            NSWorkspace.shared.open(url)
            return .handled
        })
    }

    @ViewBuilder
    private func row(_ raw: String) -> some View {
        let line = raw.trimmingCharacters(in: .whitespaces)
        if line.isEmpty {
            Color.clear.frame(height: 2)
        } else if line.hasPrefix("### ") {
            Text(inline(String(line.dropFirst(4)))).font(.subheadline.weight(.semibold))
        } else if line.hasPrefix("## ") {
            Text(inline(String(line.dropFirst(3)))).font(.headline).padding(.top, 4)
        } else if line.hasPrefix("# ") {
            Text(inline(String(line.dropFirst(2)))).font(.title3.weight(.semibold)).padding(.top, 4)
        } else if line.hasPrefix("- ") || line.hasPrefix("* ") {
            HStack(alignment: .firstTextBaseline, spacing: 6) {
                Text("•")
                Text(inline(String(line.dropFirst(2))))
            }
            .padding(.leading, 6)
        } else {
            Text(inline(line))
        }
    }

    private func inline(_ line: String) -> AttributedString {
        (try? AttributedString(markdown: line, options: .init(interpretedSyntax: .inlineOnly))) ?? AttributedString(line)
    }
}
