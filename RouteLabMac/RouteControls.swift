import SwiftUI
import CoreLocation
import UniformTypeIdentifiers

struct RouteEditBar: View {
    let planner: RoutePlanner

    var body: some View {
        let empty = planner.stops.isEmpty
        let undoTitle = empty ? "撤销清空路线" : "撤销上一步"
        HStack(spacing: MapFeedbackBar.spacing) {
            Button(action: planner.undo) {
                icon("arrow.uturn.backward")
            }
            .disabled(!planner.canUndo).help(undoTitle).accessibilityLabel(undoTitle)
            if !empty {
                Button(action: planner.clear) {
                    icon("trash")
                }
                .help("清空路线").accessibilityLabel("清空路线")
                .transition(.scale(scale: 0.8).combined(with: .opacity))
            }
        }
        .buttonStyle(.plain)
        .foregroundStyle(.primary)
        .font(.system(size: 15, weight: .semibold))
        .fixedSize()
    }

    private func icon(_ symbol: String) -> some View {
        Image(systemName: symbol)
            .frame(width: MapFeedbackBar.height, height: MapFeedbackBar.height)
            .contentShape(Circle())
            .animatedGlass(in: .circle, interactive: true)
    }
}

struct RouteControls: View {
    let session: Session
    let planner: RoutePlanner
    let names: PlaceNames
    @Binding var preview: RoutePreview
    @Binding var settings: RoutePlayback
    let showFile: ([GPXRoute]) -> Void
    let resumeDrawing: () -> Void
    let fit: () -> Void
    let focus: (CLLocationCoordinate2D) -> Void
    @State private var loading = false
    @State private var input: (rate: RouteRate, text: String)?
    @FocusState private var editing: RouteRate?
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    private var speed: Double {
        get { settings.kmh }
        nonmutating set { settings.kmh = newValue }
    }
    private var drawing: Bool { preview.source == nil }
    private var selectedRoute: GPXRoute? { drawing ? planner.route : preview.selected }
    private var showPlayback: Bool { drawing ? planner.stops.count >= 2 : preview.selected != nil }
    private var invalid: Bool { input.map { $0.rate.parse($0.text) == nil } ?? false }

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack {
                if drawing {
                    Label("步行路线", systemImage: "figure.walk").font(.headline)
                } else {
                    Text(preview.source == .file ? "GPX 轨迹" : "历史轨迹").font(.headline)
                }
                Spacer()
                Button(preview.source == .file ? "更换 GPX…" : "导入 GPX…", systemImage: "folder", action: importGPX)
                .buttonStyle(.bordered).controlSize(.small)
            }.disabled(loading || session.busy).contentTransition(.opacity)
            if drawing {
                stopList.disabled(session.busy || loading).transition(PanelMotion.reveal)
            } else {
                Button(action: resumeDrawing) {
                    Label(preview.source == .file ? "撤销导入，返回地图选点" : "返回地图选点", systemImage: "arrow.uturn.backward")
                        .frame(maxWidth: .infinity)
                }.buttonStyle(SecondaryAction()).disabled(loading || session.busy)
                    .transition(PanelMotion.reveal)
            }
            if showPlayback {
                playback.transition(PanelMotion.formReveal)
            }
        }
        .animation(PanelMotion.change, value: loading)
        .animation(PanelMotion.change, value: invalid)
        .animation(PanelMotion.change, value: session.activeRoute)
        .onChange(of: preview.selected?.id) {
            endEditing()
            if selectedRoute?.timing == .invalid { settings.mode = .constant }
        }
        .onChange(of: settings.mode) { endEditing() }
        .onChange(of: editing) { if !invalid { input = nil } }
        .onChange(of: showPlayback) { if !showPlayback { endEditing() } }
    }

    private var playback: some View {
        let route = selectedRoute
        let meters = drawing ? planner.displayMeters : route?.meters
        let duration = drawing ? meters.map { $0 * 3.6 / speed } : route.flatMap { settings.duration($0) }
        let seconds = duration.map { Int($0.rounded()) }
        let replay = route != nil && session.activeRoute == route?.id
        return VStack(alignment: .leading, spacing: 8) {
            if !drawing, let route {
                Text(route.name).lineLimit(1).truncationMode(.middle).help(route.name)
                    .contentTransition(.opacity).transition(PanelMotion.reveal)
            }
            if preview.routes.count > 1 {
                Picker("轨迹段", selection: $preview.segment) {
                    ForEach(preview.routes.indices, id: \.self) { i in Text("第 \(i + 1) 段").tag(i) }
                }.disabled(loading || session.busy)
            }
            if let timing = route?.timing {
                if timing == .invalid {
                    Text("时间戳缺失或顺序异常，仅支持指定配速。")
                        .font(.caption).foregroundStyle(.orange).fixedSize(horizontal: false, vertical: true)
                } else {
                    Picker("播放方式", selection: $settings.mode) {
                        Text("指定配速").tag(RoutePlayback.Mode.constant)
                        Text("原始节奏").tag(RoutePlayback.Mode.original)
                    }
                    .labelsHidden().pickerStyle(.segmented).frame(maxWidth: .infinity)
                    .disabled(loading || session.busy)
                }
            }
            if let route, let timing = route.timing {
                GPXPlaybackPanel(meters: route.meters, seconds: invalid ? nil : seconds,
                                 duration: duration, inferred: timing == .missing,
                                 busy: loading || session.busy, settings: $settings, fit: fit) {
                    rateEditor
                }
            } else {
                metricColumns {
                    Button(action: fit) {
                        VStack(spacing: 3) {
                            Label("查看全程", systemImage: "scope").font(.caption).foregroundStyle(Color.accentColor).frame(height: 14)
                            Text(meters.map { String(format: "%.2f km", $0 / 1000) } ?? "—")
                                .contentTransition(.numericText(value: meters ?? 0))
                        }.frame(maxWidth: .infinity).contentShape(Rectangle())
                    }.buttonStyle(.plain).disabled(route == nil).help("在地图上显示整条路线")
                } right: {
                    VStack(spacing: 3) {
                        Label("预计用时", systemImage: "clock").font(.caption).foregroundStyle(.secondary).frame(height: 14)
                        Text(invalid ? "—" : seconds.map { String(format: "%02d:%02d:%02d", $0 / 3600, $0 / 60 % 60, $0 % 60) } ?? "—")
                            .contentTransition(.numericText(value: Double(seconds ?? 0)))
                            .animation(PanelMotion.change, value: seconds)
                    }
                }.font(.system(size: 14, weight: .semibold, design: .rounded)).monospacedDigit()
                    .lineLimit(1).minimumScaleFactor(0.75).padding(.horizontal, 8)
                    .opacity(route == nil ? 0.65 : 1)
                rateEditor
            }
            Button {
                guard let route = selectedRoute else { return }
                endEditing()
                let playback = settings
                Task { await session.play(route, playback: playback) }
            } label: {
                Label(replay ? "重新播放轨迹" : "开始模拟",
                      systemImage: replay ? "arrow.clockwise" : "play.fill")
                    .contentTransition(.opacity)
                    .frame(maxWidth: .infinity)
            }.buttonStyle(PrimaryAction())
                .disabled(route == nil || duration == nil || invalid || loading || !session.canSend)
        }
    }

    private func endEditing() {
        editing = nil
        input = nil
    }

    private func metricColumns<Left: View, Right: View>(controls: Bool = false,
                                                       @ViewBuilder left: () -> Left,
                                                       @ViewBuilder right: () -> Right) -> some View {
        HStack(alignment: .bottom, spacing: 3) {
            if controls { adjust(-1) }
            left().frame(minWidth: 0, maxWidth: .infinity)
            Divider().frame(height: controls ? 36 : 30).frame(maxHeight: controls ? 50 : 36)
            right().frame(minWidth: 0, maxWidth: .infinity)
            if controls { adjust(1) }
        }
        .padding(.horizontal, controls ? 0 : 35)
    }

    private var rateEditor: some View {
        VStack(spacing: 5) {
            metricColumns(controls: true) {
                rateField(.speed)
            } right: {
                rateField(.pace)
            }
            if invalid {
                Text(input?.rate == .speed ? "请输入 0.5–200 km/h" : "每公里 0:18–120:00，例如 5:30")
                    .font(.caption).foregroundStyle(.red)
                    .transition(PanelMotion.reveal)
            }
        }.padding(8)
            .background {
                if selectedRoute?.timing == nil {
                    RoundedRectangle(cornerRadius: 14).fill(.quaternary.opacity(0.55))
                }
            }
            .disabled(session.busy || loading)
    }

    private func rateField(_ rate: RouteRate) -> some View {
        VStack(spacing: 2) {
            Text(rate.rawValue).font(.caption.weight(.medium)).foregroundStyle(.secondary)
            TextField(rate.rawValue, text: Binding(get: {
                if let input, input.rate == rate { return input.text }
                return rate.text(speed)
            }, set: { value in
                input = (rate, value)
                if let kmh = rate.parse(value) { speed = kmh }
            }))
            .focused($editing, equals: rate).textFieldStyle(.plain).multilineTextAlignment(.center)
            .font(.system(size: 18, weight: .semibold, design: .rounded)).monospacedDigit()
            .foregroundStyle(invalid && input?.rate == rate ? Color.red : Color.primary)
            .contentTransition(.numericText(value: rate == .speed ? speed : 3600 / speed))
            .animation(editing == rate ? nil : PanelMotion.change, value: speed)
            .onSubmit { if !invalid { endEditing() } }
            .help(rate == .speed ? "输入时速，例如 10.5" : "输入每公里用时，例如 5:30")
            Text(rate.unit).font(.caption2).foregroundStyle(.secondary).lineLimit(1)
        }.frame(maxWidth: .infinity)
    }

    private func adjust(_ delta: Int) -> some View {
        let next = RouteRate.adjust(speed, by: delta)
        let action = delta > 0 ? "快一点" : "慢一点"
        return Button {
            endEditing()
            if let next { speed = next }
        } label: {
            VStack(spacing: 4) {
                Image(systemName: delta > 0 ? "plus" : "minus").font(.headline)
                    .frame(width: 32, height: 32).animatedGlass(in: .circle, interactive: true)
                Text(action).font(.caption2)
            }.frame(width: 32).contentShape(Rectangle())
        }.buttonStyle(.plain).buttonRepeatBehavior(.enabled)
            .disabled(next == nil).accessibilityLabel(action).help(action)
            .animation(PanelMotion.change, value: next == nil)
    }

    @ViewBuilder private var stopList: some View {
        let stops = planner.stops
        if !stops.isEmpty {
            ScrollViewReader { reader in
                ScrollView {
                    VStack(spacing: 0) {
                        ForEach(Array(stops.enumerated()), id: \.element.id) { index, stop in
                            let last = index == stops.count - 1
                            let title = index == 0 ? "起点" : last ? "终点" : "途经点 \(index)"
                            HStack {
                                Button { focus(stop.point) } label: {
                                    HStack {
                                        VStack(spacing: 2) {
                                            Rectangle().fill(index == 0 ? Color.clear : Color.secondary.opacity(0.35)).frame(width: 1)
                                            Circle().fill(index == 0 ? Color.green : last ? Color.red : Color.accentColor)
                                                .frame(width: 9, height: 9)
                                            Rectangle().fill(last ? Color.clear : Color.secondary.opacity(0.35)).frame(width: 1)
                                        }.frame(width: 14)
                                        Text(title).font(.callout.weight(.medium)).fixedSize()
                                            .contentTransition(.opacity)
                                        Text(names.place(for: stop.point)?.name ?? "地图选点").font(.callout).foregroundStyle(.secondary)
                                            .contentTransition(.opacity)
                                            .animation(PanelMotion.change, value: names.place(for: stop.point)?.name)
                                        Spacer(minLength: 0)
                                    }.lineLimit(1).contentShape(Rectangle())
                                }.help("在地图上查看\(title)")
                                Button { planner.remove(stop.id) } label: {
                                    Image(systemName: "xmark.circle.fill").symbolRenderingMode(.hierarchical)
                                        .foregroundStyle(.secondary).frame(width: 22, height: 26).contentShape(Rectangle())
                                }.help("删除\(title)")
                            }.buttonStyle(.plain).frame(height: 28).padding(.leading, 8).padding(.trailing, 10).id(stop.id)
                                .task { names.resolve(stop.point) }
                                .transition(PanelMotion.reveal)
                        }
                    }.overlay(OverlayScrollers())
                }
                    .scrollIndicators(.automatic, axes: .vertical)
                    .frame(height: CGFloat(min(3, stops.count)) * 28)
                    .padding(.vertical, 4)
                    .background(.quaternary.opacity(0.55), in: RoundedRectangle(cornerRadius: 12))
                    .onChange(of: stops.last?.id) { _, id in
                        if let id { withAnimation(reduceMotion ? nil : PanelMotion.layout) { reader.scrollTo(id, anchor: .bottom) } }
                    }
            }
        }
    }

    private func importGPX() {
        let panel = NSOpenPanel()
        panel.allowedContentTypes = [UTType(filenameExtension: "gpx") ?? .xml]
        panel.prompt = "导入"
        guard panel.runModal() == .OK, let url = panel.url else { return }
        loading = true
        let reading = Session.Notice(.progress, "正在读取轨迹…")
        session.notice = reading
        Task {
            defer { loading = false }
            do {
                let result = try await Task.detached { try GPXRoute.load(url) }.value
                showFile(result)
                if session.notice?.id == reading.id { session.notice = nil }
            } catch {
                session.notice = Session.Notice(.failure, "无法导入轨迹", detail: error.localizedDescription)
            }
        }
    }
}
