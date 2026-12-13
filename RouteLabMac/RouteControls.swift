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
        VStack(alignment: .leading, spacing: 13) {
            Button(action: importGPX) {
                Label(routes.isEmpty ? "导入 GPX 文件…" : "更换 GPX 文件…", systemImage: "folder").frame(maxWidth: .infinity)
            }.buttonStyle(SecondaryAction()).disabled(loading || session.busy)
            if loading { ProgressView("读取轨迹…") }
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
            }.buttonStyle(SecondaryAction())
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
                Label(session.activeRoute == route.id ? "重新播放轨迹" : "开始轨迹定位",
                      systemImage: session.activeRoute == route.id ? "arrow.clockwise" : "play.fill")
                    .frame(maxWidth: .infinity)
            }.buttonStyle(PrimaryAction())
                .disabled(loading || !session.canSend)
            }
        }
        .alert("无法导入轨迹", isPresented: Binding(get: { !message.isEmpty }, set: { if !$0 { message = "" } })) {
            Button("好", role: .cancel) {}
        } message: { Text(message) }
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
