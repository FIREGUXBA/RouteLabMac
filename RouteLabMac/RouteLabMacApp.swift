import SwiftUI
import MapKit

@MainActor final class Lifecycle: NSObject, NSApplicationDelegate {
    let session = Session()
    func applicationShouldTerminateAfterLastWindowClosed(_ sender: NSApplication) -> Bool { true }
}

@main struct RouteLabMacApp: App {
    @NSApplicationDelegateAdaptor(Lifecycle.self) var lifecycle
    private let updates = ReleaseUpdates()
    var body: some Scene {
        Window("RouteLabMac", id: "main") {
            Workspace(session: lifecycle.session)
        }.defaultSize(width: 1180, height: 780)
        .windowStyle(.hiddenTitleBar)
        .commands {
            CommandGroup(after: .appInfo) {
                Button("检查更新…") { updates.check() }.disabled(!updates.canCheck)
            }
        }
        Settings { Preferences().environment(updates) }
    }
}

struct Preferences: View {
    var body: some View {
        TabView {
            Tab("通用", systemImage: "gearshape") { GeneralPreferences().frame(width: 620, height: 370) }
            Tab("权限与配置", systemImage: "checklist") {
                SetupGuide().frame(width: 620, height: 250, alignment: .top)
            }
        }
    }
}

private struct GeneralPreferences: View {
    @AppStorage("offsetMap") private var offset = true
    @AppStorage("inputGCJ02") private var gcj = false
    var body: some View {
        Form {
            Section("地图") {
                Picker("手动输入坐标系", selection: $gcj) {
                    Text("WGS-84").tag(false)
                    Text("GCJ-02").tag(true)
                }.pickerStyle(.segmented)
                Toggle("大陆地区地图使用 GCJ-02 偏移", isOn: $offset)
                Text("适用于高德底图。若底图使用 WGS-84，请关闭。切换后请重新核对选点。")
                    .font(.caption).foregroundStyle(.secondary)
            }
            UpdateSettings()
        }.formStyle(.grouped)
    }
}

struct Workspace: View {
    let session: Session
    // Both previous versions recorded completion under different keys.
    @State private var showSetup = !UserDefaults.standard.bool(forKey: "setupCompleted")
        && UserDefaults.standard.integer(forKey: "setupGuideVersion") == 0
    @Environment(\.openSettings) private var openSettings
    @AppStorage("offsetMap") private var offset = true
    @State private var camera: MapCameraPosition = .automatic
    @Namespace private var mapScope
    @State private var mapPickCount = 0
    @State private var mac = MacLocation()
    @State private var search = PlaceSearch()
    @State private var names = PlaceNames()
    @State private var region: MKCoordinateRegion?
    @State private var lat = ""
    @State private var lon = ""
    @AppStorage("inputGCJ02") private var gcj = false
    @State private var pairing = false
    @State private var routeMode = false
    @State private var planner = RoutePlanner()
    @State private var routePreview = RoutePreview()
    private var drawing: Bool { routePreview.source == nil }
    @State private var playback = RoutePlayback()
    @State private var simulationTime = Date()
    @State private var favoritesOnly = false
    @State private var columnVisibility: NavigationSplitViewVisibility = .all
    @AppStorage("panelWidth") private var panelWidth: Double = 290
    @GestureState private var panelDragWidth: Double?
    @State private var panelHover = false
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Namespace private var historySelection
    @State private var showDeviceDetail = false
    @State private var clearTarget: HistoryClearTarget?
    private var route: GPXRoute? {
        if drawing { return planner.route }
        return routePreview.selected
    }

    private var point: CLLocationCoordinate2D? {
        guard let a = Double(lat.trimmingCharacters(in: .whitespaces)), let b = Double(lon.trimmingCharacters(in: .whitespaces)) else { return nil }
        let input = CLLocationCoordinate2D(latitude: a, longitude: b)
        guard CLLocationCoordinate2DIsValid(input) else { return nil }
        return gcj ? input.fromGCJ : input
    }
    private func display(_ value: CLLocationCoordinate2D) -> CLLocationCoordinate2D { offset ? value.gcj : value }
    private func fill(_ raw: CLLocationCoordinate2D) {
        let value = gcj ? raw.gcj : raw
        lat = String(format: "%.8f", value.latitude)
        lon = String(format: "%.8f", value.longitude)
    }
    private func focus(_ position: CLLocationCoordinate2D) {
        camera = .region(.init(center: position, latitudinalMeters: 800, longitudinalMeters: 800))
    }
    private func pick(_ mapPoint: CLLocationCoordinate2D) {
        fill(offset ? mapPoint.fromGCJ : mapPoint)
        search.dismiss()
    }

    var body: some View {
        NavigationSplitView(columnVisibility: $columnVisibility) {
            List {
                Section("iPhone · \(session.phones.count)") {
                    ForEach(session.phones) { phone in
                        Button { session.switchTo(phone.id) } label: {
                            VStack(alignment: .leading, spacing: 6) {
                                HStack {
                                    Image(systemName: "iphone").font(.title2)
                                    VStack(alignment: .leading, spacing: 4) {
                                        Text(phone.name).lineLimit(1).fontWeight(.medium)
                                        Text("iOS \(phone.version) · \(phone.transport)")
                                        Text(phone.status).foregroundStyle(.secondary)
                                    }.font(.callout)
                                }
                            }.frame(maxWidth: .infinity, alignment: .leading).padding(8)
                                .background(session.selected == phone.id ? Color.accentColor.opacity(0.15) : .clear, in: RoundedRectangle(cornerRadius: 10))
                        }.buttonStyle(.plain).disabled(session.busy)
                    }
                    if session.phones.isEmpty { Text("未发现真机").foregroundStyle(.secondary) }
                    if !session.discoveryError.isEmpty { Text(session.discoveryError).foregroundStyle(.orange) }
                }
            }.navigationSplitViewColumnWidth(min: 190, ideal: 220, max: 310)
            .contentMargins(.top, 52, for: .scrollContent)
            .overlay(alignment: .topTrailing) {
                sidebarButton
                    .padding(.top, 8).padding(.trailing, 10)
                    .ignoresSafeArea(.container, edges: .top)
            }
            .safeAreaInset(edge: .bottom) {
                Button { pairing = true } label: { Label("配对设备", systemImage: "plus") }
                    .buttonStyle(SecondaryAction()).padding()
                    .popover(isPresented: $pairing) {
                        VStack(alignment: .leading, spacing: 14) {
                            Text("无线配对").font(.headline)
                            Text("iOS 27 及以上请连接同一 Wi-Fi，在 Device Hub 点 + → Pair Nearby Device，按提示确认信任并开启开发者模式。旧系统首次配对需要 USB。")
                            Button("打开 Device Hub") { pairing = false; Task { await session.pair() } }.buttonStyle(PrimaryAction())
                        }.padding().frame(width: 300)
                    }
            }
        } detail: {
            map.safeAreaInset(edge: .trailing, spacing: 0) { sidePanel }
        }
        .frame(minWidth: 920, minHeight: 650)
        .onChange(of: gcj) { old, _ in
            guard let a = Double(lat.trimmingCharacters(in: .whitespaces)),
                  let b = Double(lon.trimmingCharacters(in: .whitespaces)) else { return }
            let pos = CLLocationCoordinate2D(latitude: a, longitude: b)
            if CLLocationCoordinate2DIsValid(pos) { fill(old ? pos.fromGCJ : pos) }
        }
        .toolbar(.hidden)
        .sheet(isPresented: $showSetup) {
            SetupGuide(finish: { showSetup = false })
                .frame(width: 620)
                .onAppear { UserDefaults.standard.set(true, forKey: "setupCompleted") }
        }
        .task { mac.request(quiet: true) }
        .task(id: showSetup) {
            guard !showSetup else { return }
            while !Task.isCancelled {
                await session.refresh()
                try? await Task.sleep(for: .seconds(6))
            }
        }
    }

    // 地图预留区域直到松手才变化，浮动控件实时跟随面板左边缘。
    private var panelDelta: CGFloat { (panelDragWidth ?? panelWidth) - panelWidth }

    private var map: some View {
        let latest = session.latest
        let simulated = latest?.position(at: simulationTime)
        return MapReader { reader in
            Map(position: $camera, scope: mapScope) {
                if let fix = mac.location {
                    Annotation("此 Mac", coordinate: display(fix.coordinate), anchor: .center) {
                        Circle().fill(.blue).frame(width: 14, height: 14)
                            .overlay(Circle().stroke(.white, lineWidth: 2)).shadow(radius: 2)
                    }
                }
                if routeMode && drawing {
                    ForEach(Array(planner.preview.enumerated()), id: \.offset) { _, path in
                        MapPolyline(coordinates: path.map(display)).stroke(.blue, lineWidth: 5)
                    }
                    ForEach(Array(planner.stops.enumerated()), id: \.element.id) { index, stop in
                        let last = index == planner.stops.count - 1
                        Marker(index == 0 ? "起点" : last ? "终点" : "途经点 \(index)",
                               systemImage: index == 0 ? "figure.walk" : last ? "flag.fill" : "mappin",
                               coordinate: display(stop.point))
                            .tint(index == 0 ? Color.green : last ? Color.red : Color.blue)
                    }
                } else if routeMode, let route {
                    MapPolyline(coordinates: route.points.map(display)).stroke(.blue, lineWidth: 5)
                    if let start = route.points.first, let end = route.points.last {
                        Marker("起点", coordinate: display(start)).tint(.green)
                        Marker("终点", coordinate: display(end)).tint(.red)
                    }
                } else if !routeMode {
                    if let point, !overlaps(point, simulated) { Marker("选点", coordinate: display(point)).tint(.blue) }
                }
                if let latest, let simulated {
                    Annotation(latest.kmh == nil ? "iPhone · 已发送" : "iPhone · 估算", coordinate: display(simulated)) {
                        Image(systemName: "iphone").font(.headline.bold()).foregroundStyle(.white)
                            .frame(width: 30, height: 30).background(.orange, in: Circle())
                            .overlay(Circle().stroke(.white, lineWidth: 2)).shadow(radius: 2)
                    }.annotationTitles(.visible)
                }
            }
            .onMapCameraChange { region = $0.region }
            .onTapGesture { p in
                guard let c = reader.convert(p, from: .local) else { return }
                if routeMode {
                    guard drawing, !session.busy else { return }
                    planner.add(offset ? c.fromGCJ : c, offset: offset)
                    search.dismiss()
                    return
                }
                mapPickCount += 1
                pick(c)
            }
            .mapControls { MapScaleView() }
            .ignoresSafeArea(.container, edges: .top)
            .overlay {
                if !routeMode && !showSetup && session.notice == nil {
                    MapPickHint().id(mapPickCount)
                        .opacity(pairing || clearTarget != nil || session.busy || !search.results.isEmpty || !search.status.isEmpty ? 0 : 1)
                }
            }
            .overlay(alignment: .top) {
                if !showSetup && !pairing && clearTarget == nil && search.results.isEmpty && search.status.isEmpty {
                    MapFeedbackBar(session: session, planner: planner, drawing: routeMode && drawing)
                        .padding(.top, 66).padding(.horizontal, 12).padding(.trailing, panelDelta)
                }
            }
            .onChange(of: session.history.error, initial: true) { _, error in
                if let error { session.notice = .init(.failure, error) }
            }
            .overlay(alignment: .bottomTrailing) {
                HStack(alignment: .bottom, spacing: 8) {
                    MapCompass(scope: mapScope).mapControlVisibility(.visible)
                    VStack(spacing: 8) {
                        Button {
                            if let latest { withAnimation { focus(display(latest.position(at: Date()))) } }
                        } label: {
                            Image(systemName: "iphone").font(.system(size: 17, weight: .semibold))
                                .foregroundStyle(latest == nil ? Color.secondary : .orange)
                                .frame(width: 36, height: 36).contentShape(Circle())
                        }.iconAction()
                            .disabled(latest == nil).accessibilityLabel("定位到 iPhone 模拟位置")
                            .help(latest == nil ? "当前设备无模拟位置" : "定位到 iPhone 模拟位置")
                        macLocationButton
                        MapZoomStepper(scope: mapScope)
                    }
                }.padding(.trailing, 10 + panelDelta).padding(.bottom, 10)
            }
            .task(id: latest?.id) {
                simulationTime = Date()
                guard let latest, latest.kmh != nil else { return }
                while simulationTime.timeIntervalSince(latest.sent) < latest.duration {
                    do { try await Task.sleep(for: .seconds(1)) } catch { return }
                    simulationTime = Date()
                }
            }
            .onChange(of: mac.location) { _, fix in
                if let fix { withAnimation { focus(display(fix.coordinate)) } }
            }
            .overlay(alignment: .top) {
                GlassEffectContainer(spacing: 6) {
                    HStack(spacing: 8) {
                        if columnVisibility != .all { sidebarButton }
                        deviceBadge
                        searchField
                        Spacer(minLength: 0)
                        settingsButton
                    }
                }
                .frame(maxWidth: .infinity, alignment: .leading)
                .padding(.top, 8).padding(.trailing, 8 + panelDelta)
                .padding(.leading, columnVisibility == .all ? 8 : 78)
                .ignoresSafeArea(.container, edges: .top)
            }
        }.mapScope(mapScope)
    }

    private var searchField: some View {
        HStack(spacing: 8) {
            Image(systemName: "magnifyingglass").foregroundStyle(.secondary)
            TextField("搜索地点", text: Binding(get: { search.query }, set: { search.search($0, near: region) }))
                .textFieldStyle(.plain).onSubmit { search.search(search.query, near: region, submit: true) }
            if !search.query.isEmpty {
                Button("清空", systemImage: "xmark.circle.fill") { search.search("", near: region) }
                    .labelStyle(.iconOnly).buttonStyle(.plain)
            }
        }
        .padding(.horizontal, 13)
        .frame(maxWidth: 330).frame(height: MapFeedbackBar.height)
        .animatedGlass(in: .capsule, interactive: true)
        .overlay(alignment: .topLeading) {
            if !search.status.isEmpty || !search.results.isEmpty {
                searchPanel.offset(y: 44)
            }
        }
        .animation(.smooth, value: !search.status.isEmpty || !search.results.isEmpty)
    }

    private var searchPanel: some View {
        VStack(alignment: .leading, spacing: 10) {
            if !search.status.isEmpty { Text(search.status).font(.caption) }
            if !search.results.isEmpty { searchResults }
        }
        .padding(13)
        .frame(width: 330, alignment: .leading)
        .animatedGlass(in: .rect(cornerRadius: 16))
    }

    private var sidebarButton: some View {
        Button {
            withAnimation { columnVisibility = columnVisibility == .all ? .detailOnly : .all }
        } label: {
            Image(systemName: columnVisibility == .all ? "sidebar.left" : "sidebar.right")
                .font(.system(size: 15, weight: .semibold))
                .frame(width: 36, height: 36).contentShape(Circle())
        }.iconAction()
            .help(columnVisibility == .all ? "收起侧边栏" : "展开侧边栏")
            .accessibilityLabel(columnVisibility == .all ? "收起侧边栏" : "展开侧边栏")
            .keyboardShortcut("s", modifiers: [.command, .control])
    }

    private var settingsButton: some View {
        Button { openSettings() } label: {
            Image(systemName: "gearshape").font(.system(size: 15, weight: .semibold))
                .frame(width: 36, height: 36).contentShape(Circle())
        }.iconAction()
            .help("设置").accessibilityLabel("打开设置")
    }

    private var searchResults: some View {
        let results = search.results
        return ScrollView {
            LazyVStack(spacing: 0) {
                ForEach(results) { result in
                    Button {
                        search.choose(result) { position in
                            if !routeMode { pick(position) } else { search.dismiss() }
                            focus(position)
                        }
                    } label: {
                        VStack(alignment: .leading, spacing: 3) {
                            Text(result.title).fontWeight(.medium).lineLimit(1)
                            if !result.address.isEmpty {
                                Text(result.address).font(.caption).foregroundStyle(.secondary).lineLimit(1)
                            }
                        }.frame(maxWidth: .infinity, minHeight: 48, alignment: .leading).contentShape(Rectangle())
                    }.buttonStyle(.plain).help(result.title + " · " + result.address)
                    if result.id != results.last?.id { Divider() }
                }
            }
            .padding(.trailing, 9)
            .overlay(OverlayScrollers())
        }
        // 抵消面板右侧内边距，让覆盖式滚动条贴近面板边缘；列表内容靠 .padding(.trailing, 9) 保持原位。
        .padding(.trailing, -9)
        .frame(height: min(320, CGFloat(results.count) * 49)).id(search.query)
    }

    private var deviceBadge: some View {
        let phone = session.phone
        let tone: Color = phone == nil ? .secondary : (phone?.state == "connected" || phone?.reachable == true) ? .green : .secondary
        return Button {
            withAnimation(.snappy) { showDeviceDetail.toggle() }
        } label: {
            HStack(spacing: 8) {
                Image(systemName: "iphone").font(.callout)
                    .foregroundStyle(phone == nil ? Color.secondary : Color.accentColor)
                Text(phone?.name ?? "请先在左侧选择 iPhone").font(.callout.weight(.semibold)).lineLimit(1)
                if let phone {
                    if showDeviceDetail {
                        Text("iOS \(phone.version) · \(phone.transport)").font(.caption).foregroundStyle(.secondary).lineLimit(1)
                    }
                    HStack(spacing: 4) {
                        Circle().fill(tone).frame(width: 6, height: 6)
                        if showDeviceDetail { Text(phone.status).font(.caption).foregroundStyle(.secondary) }
                    }
                }
            }
            .padding(.horizontal, 13)
            .frame(height: 36)
            .fixedSize(horizontal: true, vertical: false)
            .contentShape(Capsule())
        }
        .buttonStyle(.plain)
        .animatedGlass(in: .capsule, interactive: true)
        .help(showDeviceDetail ? "点击收起设备详情" : "点击展开设备详情")
        .accessibilityLabel(showDeviceDetail ? "收起设备详情" : "展开设备详情")
    }

    private var macLocationButton: some View {
        Button { mac.request() } label: {
            ZStack {
                if mac.loading { ProgressView().controlSize(.small) }
                else { Image(systemName: "location.fill").font(.system(size: 16)).foregroundStyle(Color.accentColor) }
            }.frame(width: 36, height: 36).contentShape(Circle())
        }
        .iconAction()
        .disabled(mac.loading).help("定位到当前 Mac 位置").accessibilityLabel("定位到当前 Mac 位置")
        .alert("无法获取 Mac 位置", isPresented: Binding(get: { mac.error != nil }, set: { if !$0 { mac.error = nil } })) {
            if mac.denied {
                Button("打开定位服务") {
                    NSWorkspace.shared.open(URL(string: "x-apple.systempreferences:com.apple.settings.PrivacySecurity.extension?Privacy_LocationServices")!)
                }
            }
            Button("关闭", role: .cancel) {}
        } message: { Text(mac.error ?? "") }
    }

    private var inspector: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack(spacing: 10) {
                ModeCard(title: "静态定位", systemImage: "mappin.and.ellipse", isSelected: !routeMode) {
                    routeMode = false
                }
                ModeCard(title: "轨迹定位", systemImage: "point.topleft.down.to.point.bottomright.curvepath", isSelected: routeMode) {
                    routeMode = true
                }
            }
            .disabled(session.busy)
            .opacity(session.busy ? 0.5 : 1)
            .onChange(of: routeMode) { _, enabled in
                if enabled { fitRoute() } else if let point { focus(display(point)) }
            }
            .onChange(of: offset) { _, value in planner.changeOffset(value) }
            ZStack(alignment: .topLeading) {
                if routeMode {
                    RouteControls(session: session, planner: planner, names: names, preview: $routePreview,
                                  settings: $playback, showFile: showFile,
                                  resumeDrawing: resumeDrawing, fit: fitRoute,
                                  focus: { focus(display($0)) })
                        .onChange(of: route?.id) { if !drawing { fitRoute() } }
                        .transition(PanelMotion.formReveal)
                } else {
                    VStack(alignment: .leading, spacing: 8) { staticControls }
                        .transition(PanelMotion.formReveal)
                }
            }
            .padding(.vertical, 4).clipped().padding(.vertical, -4)
            Button { Task { await session.restoreLocation() } } label: {
                locationActionLabel("恢复到默认定位", icon: "arrow.uturn.backward", command: .clear)
            }.buttonStyle(SecondaryAction()).disabled(!session.canSend)
                .help("停止模拟定位，让所选 iPhone 使用自身定位服务")
        }.textSelection(.enabled)
    }

    /// 右侧面板：上方控件固定，历史/收藏切换浮在列表之上，列表顶部使用渐变模糊边缘。
    private func resizedPanelWidth(_ drag: DragGesture.Value) -> Double {
        min(max(panelWidth - drag.translation.width, 260), 460)
    }

    private var sidePanel: some View {
        VStack(alignment: .leading, spacing: 0) {
            // 模式栏和表单按内容高度排版，只有途经点和历史列表参与滚动。
            inspector
                .frame(maxWidth: .infinity, alignment: .leading)
                .fixedSize(horizontal: false, vertical: true)
                .padding(.horizontal, 16).padding(.top, 12).padding(.bottom, 4)
            ZStack(alignment: .top) {
                ScrollView {
                    historyEntries
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .padding(.horizontal, 16)
                        .padding(.top, 56)
                        .padding(.bottom, 16)
                        .overlay(OverlayScrollers())
                }
                .scrollEdgeEffectStyle(.soft, for: .top)
                .mask(
                    VStack(spacing: 0) {
                        LinearGradient(stops: [
                            .init(color: .clear, location: 0),
                            .init(color: .clear, location: 0.55),
                            .init(color: .black, location: 1)
                        ], startPoint: .top, endPoint: .bottom)
                            .frame(height: 56)
                        Rectangle().fill(.black)
                    }
                )
                historyHeader
                    .padding(.horizontal, 16).padding(.top, 6)
            }
            .frame(minHeight: routeMode && !drawing ? 110 : 200)
            .layoutPriority(-1)
        }
        .animation(PanelMotion.layout, value: routeMode)
        .animation(PanelMotion.layout, value: routePreview.selected?.id)
        .animation(PanelMotion.layout, value: playback.mode)
        .animation(PanelMotion.layout, value: planner.stops.map(\.id))
        .animation(PanelMotion.layout, value: planner.route?.id)
        .animation(PanelMotion.layout, value: favoritesOnly)
        .animation(PanelMotion.change, value: session.pendingCommand)
        .animation(PanelMotion.change, value: session.canSend)
        .transaction { transaction in
            if reduceMotion || panelDragWidth != nil { transaction.disablesAnimations = true; transaction.animation = nil }
        }
        .frame(width: panelDragWidth ?? panelWidth)
        .clipShape(RoundedRectangle(cornerRadius: 24, style: .continuous))
        .animatedGlass(in: .rect(cornerRadius: 24))
        .overlay(alignment: .leading) {
            Rectangle()
                .fill(Color.clear)
                .frame(width: 12)
                .contentShape(Rectangle())
                .overlay(alignment: .leading) {
                    Capsule()
                        .fill(Color.secondary.opacity(panelHover ? 0.5 : 0.16))
                        .frame(width: 3, height: 40)
                        .animation(reduceMotion ? nil : PanelMotion.change, value: panelHover)
                        .padding(.leading, 4)
                }
                .onHover { panelHover = $0 }
                .pointerStyle(.columnResize)
                .gesture(
                    // 手柄会随宽度移动，用窗口坐标计算位移，避免把手柄自身的移动算进去。
                    DragGesture(minimumDistance: 1, coordinateSpace: .global)
                        .updating($panelDragWidth) { value, width, transaction in
                            transaction.disablesAnimations = true
                            width = resizedPanelWidth(value)
                        }
                        .onEnded { value in
                            panelWidth = resizedPanelWidth(value)
                        }
                )
        }
        .padding(.vertical, 10).padding(.trailing, 10)
        // 拖动中预留宽度保持不变，地图不会跟着重新布局；松手后再提交新宽度
        .frame(width: panelWidth + 10, alignment: .trailing)
        .ignoresSafeArea(.container, edges: .top)
    }

    private func overlaps(_ a: CLLocationCoordinate2D, _ b: CLLocationCoordinate2D?) -> Bool {
        guard let b else { return false }
        return abs(a.latitude - b.latitude) < 0.000001 && abs(a.longitude - b.longitude) < 0.000001
    }

    private var historyHeader: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack(spacing: 4) {
                historyToggle("clock.arrow.circlepath", "定位历史", isOn: !favoritesOnly) {
                    favoritesOnly = false
                }
                historyToggle("star", "收藏", isOn: favoritesOnly) {
                    favoritesOnly = true
                }
            }
            .padding(4)
            .background(Color.secondary.opacity(0.16), in: Capsule())
            .frame(maxWidth: .infinity)
        }
    }

    private func historyToggle(_ icon: String, _ label: String, isOn: Bool, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Image(systemName: icon)
                .font(.system(size: 15, weight: .semibold))
                .foregroundStyle(isOn ? Color.black.opacity(0.85) : Color.secondary)
                .frame(width: 32, height: 32)
                .background {
                    if isOn {
                        Circle().fill(.white).matchedGeometryEffect(id: "selection", in: historySelection)
                    }
                }
                .shadow(color: .black.opacity(isOn ? 0.14 : 0), radius: 2, y: 1)
                .contentShape(Circle())
        }
        .buttonStyle(.plain)
        .accessibilityLabel(label)
        .accessibilityAddTraits(isOn ? .isSelected : [])
        .help(label)
    }

    private var historyEntries: some View {
        let items = session.history.entries.filter { $0.device == session.selected && (!favoritesOnly || $0.favorite) }
        let today = items.filter { Calendar.current.isDateInToday($0.sent) }
        let earlier = items.filter { !Calendar.current.isDateInToday($0.sent) }
        return VStack(alignment: .leading, spacing: 10) {
            if items.isEmpty {
                Text(favoritesOnly ? "点击记录旁的星标收藏" : "成功发送后，定位记录会显示在这里")
                    .font(.callout).foregroundStyle(.secondary)
                    .contentTransition(.opacity).transition(PanelMotion.reveal)
            }
            if !today.isEmpty {
                historyGroupHeader("今天", entries: today).transition(PanelMotion.reveal)
                LazyVStack(spacing: 8) {
                    ForEach(today) { item in
                        historyRow(item).transition(PanelMotion.reveal)
                    }
                }.transition(PanelMotion.reveal)
            }
            if !earlier.isEmpty {
                historyGroupHeader("更早", entries: earlier).transition(PanelMotion.reveal)
                LazyVStack(spacing: 8) {
                    ForEach(earlier) { item in
                        historyRow(item).transition(PanelMotion.reveal)
                    }
                }.transition(PanelMotion.reveal)
            }
        }
        .animation(PanelMotion.layout, value: items.map(\.id))
        .alert("清除定位记录", isPresented: Binding(get: { clearTarget != nil }, set: { if !$0 { clearTarget = nil } })) {
            Button("清除", role: .destructive) {
                if let target = clearTarget { session.history.remove(target.ids) }
                clearTarget = nil
            }
            Button("取消", role: .cancel) { clearTarget = nil }
        } message: {
            if let target = clearTarget {
                Text("将删除「\(target.title)」的 \(target.ids.count) 条记录，删除后无法恢复。")
            }
        }
    }

    private func historyGroupHeader(_ title: String, entries: [LocationEntry]) -> some View {
        HStack {
            Text(title).font(.callout.weight(.semibold)).foregroundStyle(.secondary)
            Spacer(minLength: 0)
            Button("清除") {
                clearTarget = HistoryClearTarget(title: title, ids: Set(entries.map(\.id)))
            }
            .font(.callout)
            .buttonStyle(.plain)
            .foregroundStyle(Color.accentColor)
        }
    }

    private func historyRow(_ item: LocationEntry) -> some View {
        let coordinate = item.samples[0].coordinate
        let place = item.kmh == nil ? names.place(for: coordinate) : nil
        return HStack(spacing: 10) {
            Image(systemName: item.kmh == nil ? (place?.symbol ?? "mappin") : "point.topleft.down.to.point.bottomright.curvepath")
                .contentTransition(.symbolEffect(.replace))
                .font(.system(size: 14, weight: .semibold))
                .foregroundStyle(.white)
                .frame(width: 30, height: 30)
                .background(item.kmh == nil ? Color.orange : Color.secondary.opacity(0.6), in: Circle())
            Button { preview(item) } label: {
                VStack(alignment: .leading, spacing: 3) {
                    Text(place?.name ?? item.name)
                        .contentTransition(.opacity)
                        .font(.callout.weight(.semibold)).lineLimit(1).truncationMode(.tail)
                    Text(String(format: "%.5f, %.5f", coordinate.latitude, coordinate.longitude))
                        .font(.caption).foregroundStyle(.secondary).lineLimit(1)
                }.frame(maxWidth: .infinity, alignment: .leading).contentShape(Rectangle())
            }.buttonStyle(.plain).disabled(session.busy).help(historyHelp(item))
            Button { session.history.toggle(item.id) } label: {
                Image(systemName: item.favorite ? "star.fill" : "star")
                    .contentTransition(.symbolEffect(.replace))
                    .foregroundStyle(item.favorite ? Color.orange : .secondary).frame(width: 24, height: 28)
            }.buttonStyle(.plain).help(item.favorite ? "取消收藏" : "收藏定位")
        }
        .padding(9)
        .background(.quaternary.opacity(0.55), in: RoundedRectangle(cornerRadius: 10))
        .task { names.resolve(coordinate) }
        .animation(PanelMotion.change, value: place?.name)
        .animation(PanelMotion.change, value: item.favorite)
    }

    private func historyHelp(_ item: LocationEntry) -> String {
        var parts = [item.sent.formatted(.dateTime.month().day().hour().minute().second())]
        if let kmh = item.kmh { parts.append(String(format: "%.1f km/h", kmh)) }
        if item.settings.mode == .original {
            parts.append(String(format: "原始节奏 %.1f×", item.settings.multiplier))
        }
        parts.append("在地图预览并填入定位设置")
        return parts.joined(separator: " · ")
    }

    private func showFile(_ routes: [GPXRoute]) {
        playback = RoutePlayback(kmh: playback.kmh)
        if routes.count == 1, let route = routes.first, route.points.count == 1, let point = route.points.first {
            _ = routePreview.dismiss()
            routeMode = false
            fill(point)
            focus(display(point))
            search.dismiss()
            return
        }
        routePreview.show(routes, from: .file, region: region)
    }

    private func preview(_ entry: LocationEntry) {
        if let saved = entry.savedRoute {
            routePreview.show([saved], from: .history, region: region)
            playback = entry.settings
            routeMode = true
            fitRoute()
        } else if let point = entry.samples.first?.coordinate {
            routeMode = false
            fill(point)
            focus(display(point))
        }
    }

    private func resumeDrawing() {
        playback.mode = .constant
        if let previous = routePreview.dismiss() {
            camera = .region(previous)
        } else if planner.route != nil {
            fitRoute()
        } else if let start = planner.stops.first {
            focus(display(start.point))
        }
    }

    private func fitRoute() {
        guard let route else { return }
        var bounds = MKMapRect.null
        for point in route.points {
            bounds = bounds.union(MKMapRect(origin: MKMapPoint(display(point)), size: .init(width: 1, height: 1)))
        }
        camera = .rect(bounds.insetBy(dx: -max(180, bounds.width * 0.25), dy: -max(180, bounds.height * 0.35)))
    }

    private func locationActionLabel(_ title: String, icon: String, command: Session.Command) -> some View {
        let loading = session.pendingCommand == command
        return Label(title, systemImage: icon)
            .opacity(loading ? 0 : 1)
            .frame(maxWidth: .infinity)
            .overlay {
                if loading { ProgressView().controlSize(.small).transition(.opacity.combined(with: .scale)) }
            }
            .accessibilityLabel(title)
            .accessibilityValue(loading ? "正在执行" : "")
    }

    @ViewBuilder private var staticControls: some View {
            Grid(alignment: .leading, verticalSpacing: 10) {
                GridRow { Text("纬度"); TextField("−90 … 90", text: $lat) }
                GridRow { Text("经度"); TextField("−180 … 180", text: $lon) }
            }.textFieldStyle(.roundedBorder).onSubmit { if let point { focus(display(point)) } }
            Button { if let point { Task { await session.locate(point) } } } label: {
                locationActionLabel("将手机定位到这里", icon: "location.fill", command: .coordinate)
            }.buttonStyle(PrimaryAction()).disabled(point == nil || !session.canSend)
    }
}

/// 定位模式卡片：缩略图 + 下方标题，选中项加蓝色描边。
private struct ModeCard: View {
    let title: String
    let systemImage: String
    let isSelected: Bool
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            Label(title, systemImage: systemImage)
                .font(.callout.weight(isSelected ? .semibold : .regular))
                .foregroundStyle(isSelected ? Color.accentColor : Color.secondary)
                .frame(maxWidth: .infinity, minHeight: 34)
                .background(isSelected ? Color.accentColor.opacity(0.14) : Color.secondary.opacity(0.08),
                            in: RoundedRectangle(cornerRadius: 10))
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityLabel(title)
        .accessibilityAddTraits(isSelected ? .isSelected : [])
    }
}

private struct HistoryClearTarget {
    let title: String
    let ids: Set<UUID>
}
