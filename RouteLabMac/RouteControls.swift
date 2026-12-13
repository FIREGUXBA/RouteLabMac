import SwiftUI
import UniformTypeIdentifiers

struct RouteControls: View {
    let session: Session
    @Binding var routes: [GPXRoute]
    @Binding var segment: Int
    @Binding var speed: Double
    let fit: () -> Void
    @State private var loading = false
    @State private var message = ""

    var body: some View {
        Button(action: importGPX) {
            Label(routes.isEmpty ? "导入 GPX 文件…" : "更换 GPX 文件…", systemImage: "folder").frame(maxWidth: .infinity)
        }.controlSize(.large).disabled(loading || session.busy)
        if loading { ProgressView("读取轨迹…") }
        if !message.isEmpty { Text(message).foregroundStyle(.orange) }
        if routes.indices.contains(segment) {
            let route = routes[segment]
            Text(route.name).lineLimit(2).truncationMode(.middle).help(route.name)
            if routes.count > 1 {
                Picker("轨迹段", selection: $segment) {
                    ForEach(routes.indices, id: \.self) { i in Text("第 \(i + 1) 段").tag(i) }
                }
            }
            Button(action: fit) {
                Label(String(format: "%.2f km · %d 个点", route.meters / 1000, route.points.count), systemImage: "scope")
            }.buttonStyle(.link)
            Stepper(value: $speed, in: 0.5...200, step: 0.5) {
                Text(String(format: "匀速  %.1f km/h", speed)).monospacedDigit()
            }
            let seconds = Int((route.meters * 3.6 / speed).rounded(.up))
            Text(String(format: "预计用时  %02ld:%02ld:%02ld", seconds / 3600, seconds / 60 % 60, seconds % 60))
                .monospacedDigit().foregroundStyle(.secondary)
            Button {
                let kmh = speed
                Task { await session.play(route, kmh: kmh) }
            } label: {
                Text(session.activeRoute == route.id ? "重新播放轨迹" : "开始轨迹定位").frame(maxWidth: .infinity)
            }.buttonStyle(.borderedProminent).controlSize(.large)
                .disabled(loading || !session.canSend || session.needsClear)
        }
    }

    private func importGPX() {
        let panel = NSOpenPanel()
        panel.allowedContentTypes = [UTType(filenameExtension: "gpx") ?? .xml]
        panel.prompt = "导入"
        guard panel.runModal() == .OK, let url = panel.url else { return }
        loading = true
        message = ""
        Task {
            defer { loading = false }
            do {
                let result = try await Task.detached { try GPXRoute.load(url) }.value
                segment = 0
                routes = result
            } catch { message = error.localizedDescription }
        }
    }
}
