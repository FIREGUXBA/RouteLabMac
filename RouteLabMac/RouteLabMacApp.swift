import SwiftUI
import MapKit

@MainActor final class Lifecycle: NSObject, NSApplicationDelegate {
    let session = Session()
    func applicationShouldTerminateAfterLastWindowClosed(_ sender: NSApplication) -> Bool { true }
    func applicationShouldTerminate(_ sender: NSApplication) -> NSApplication.TerminateReply {
        Task {
            while session.closing { try? await Task.sleep(for: .milliseconds(100)) }
            session.closing = true
            await session.cleanup()
            if !session.pending.isEmpty {
                let alert = NSAlert()
                alert.messageText = "有 \(session.pending.count) 台设备尚未确认清除定位"
                alert.informativeText = "已记录设备标识。下次连接后请检查并清除模拟定位。"
                alert.runModal()
            }
            sender.reply(toApplicationShouldTerminate: true)
        }
        return .terminateLater
    }
}

@main struct RouteLabMacApp: App {
    @NSApplicationDelegateAdaptor(Lifecycle.self) var lifecycle
    var body: some Scene {
        Window("RouteLabMac", id: "main") {
            Workspace(session: lifecycle.session)
        }.defaultSize(width: 1180, height: 780)
        Settings { Preferences(session: lifecycle.session) }
    }
}

struct Preferences: View {
    let session: Session

    var body: some View {
        TabView {
            Tab("通用", systemImage: "gearshape") { GeneralPreferences() }
            Tab("权限与配置", systemImage: "checklist") { SetupGuide(session: session) }
        }.frame(width: 620, height: 560)
    }
}

private struct GeneralPreferences: View {
    @AppStorage("team") private var team = ""
    @AppStorage("bundle") private var bundle = ""
    @AppStorage("project") private var project = ""
    @AppStorage("offsetMap") private var offset = true
    var body: some View {
        Form {
            Section("地图") {
                Toggle("大陆地区地图使用 GCJ-02 偏移", isOn: $offset)
                Text("适用于高德底图。若底图使用 WGS-84，请关闭。切换后请重新核对选点。")
                    .font(.caption).foregroundStyle(.secondary)
            }
            Section("iPhone 调试签名") {
                TextField("Team ID", text: $team, prompt: Text("沿用工程"))
                TextField("Bundle ID", text: $bundle, prompt: Text("沿用工程"))
                Text("在 Xcode 登录开发账号后填写团队 ID 和唯一应用标识。留空将使用工程配置。")
                    .font(.caption).foregroundStyle(.secondary)
            }
            Section("RouteLab 源码") {
                Text(project.isEmpty ? "使用随包附带的工程" : project).lineLimit(2).truncationMode(.middle)
                HStack {
                    Button("选择本地工程…") {
                        let panel = NSOpenPanel()
                        panel.canChooseFiles = true
                        if panel.runModal() == .OK, let url = panel.url, url.lastPathComponent == "RouteLab.xcodeproj" { project = url.path }
                    }
                    Button("恢复随包工程") { project = "" }.disabled(project.isEmpty)
                }
            }
        }.formStyle(.grouped)
    }
}

struct Workspace: View {
    let session: Session
    // Both previous versions recorded completion under different keys.
    @State private var showSetup = !UserDefaults.standard.bool(forKey: "setupCompleted")
        && UserDefaults.standard.integer(forKey: "setupGuideVersion") == 0
    @AppStorage("offsetMap") private var offset = true
    @State private var camera: MapCameraPosition = .automatic
    @State private var query = ""
    @State private var matches: [MKMapItem] = []
    @State private var searchStatus = ""
    @State private var searchTask: Task<Void, Never>?
    @State private var region: MKCoordinateRegion?
    @State private var lat = ""
    @State private var lon = ""
    @State private var gcj = false
    @State private var pairing = false
    @State private var showLog = true
    @AppStorage("team") private var team = ""
    @AppStorage("bundle") private var bundle = ""
    @AppStorage("project") private var project = ""

    private var point: CLLocationCoordinate2D? {
        guard let a = Double(lat.trimmingCharacters(in: .whitespaces)), let b = Double(lon.trimmingCharacters(in: .whitespaces)) else { return nil }
        let input = CLLocationCoordinate2D(latitude: a, longitude: b)
        guard CLLocationCoordinate2DIsValid(input) else { return nil }
        return gcj ? input.fromGCJ : input
    }
    private var probe: Probe { Probe(team: team, bundle: bundle, project: project) }

    private func confirmInstall(_ name: String) -> Bool {
        let alert = NSAlert()
        alert.messageText = "在「\(name)」上安装 RouteLab？"
        alert.informativeText = "此手机需要先安装 RouteLab。将使用本机 Xcode 构建并签名，安装成功后自动应用所选位置。无需打开手机上的 App。"
        alert.addButton(withTitle: "安装并应用定位")
        alert.addButton(withTitle: "取消")
        return alert.runModal() == .alertFirstButtonReturn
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
        matches = []
        searchStatus = ""
        searchTask?.cancel()
    }
    private func search() {
        searchTask?.cancel()
        matches = []
        guard !query.isEmpty else { searchStatus = ""; return }
        searchStatus = "搜索中…"
        let request = MKLocalSearch.Request()
        request.naturalLanguageQuery = query
        if let region { request.region = region }
        searchTask = Task {
            do {
                let response = try await MKLocalSearch(request: request).start()
                guard !Task.isCancelled else { return }
                matches = Array(response.mapItems.prefix(6))
                searchStatus = matches.isEmpty ? "未找到地点" : ""
            } catch { if !Task.isCancelled { searchStatus = error.localizedDescription } }
        }
    }

    var body: some View {
        NavigationSplitView {
            List {
                Section("iPhone · \(session.phones.count)") {
                    ForEach(session.phones) { phone in
                        Button { Task { await session.switchTo(phone.id) } } label: {
                            HStack {
                                Image(systemName: "iphone").font(.title2)
                                VStack(alignment: .leading, spacing: 4) {
                                    Text(phone.name).lineLimit(1).fontWeight(.medium)
                                    Text("iOS \(phone.version) · \(phone.transport)")
                                    Text(session.pending.contains(phone.id) ? "\(phone.status) · 待清除" : phone.status)
                                        .foregroundStyle(session.pending.contains(phone.id) ? .orange : .secondary)
                                }.font(.callout)
                            }.frame(maxWidth: .infinity, alignment: .leading).padding(8)
                                .background(session.selected == phone.id ? Color.accentColor.opacity(0.15) : .clear, in: RoundedRectangle(cornerRadius: 10))
                        }.buttonStyle(.plain).disabled(session.busy || session.closing)
                        if session.selected == phone.id, session.debug != nil, let fix = session.fix {
                            VStack(alignment: .leading, spacing: 5) {
                                ViewThatFits(in: .horizontal) {
                                    Text("实测  \(fix.location.coordinate.label)").fixedSize()
                                    Text("实测\n\(fix.location.coordinate.label)").fixedSize(horizontal: false, vertical: true)
                                }
                                Text("\(fix.simulated ? "模拟来源" : "设备回报") · \(fix.date.formatted(date: .omitted, time: .standard))")
                                    .foregroundStyle(.secondary)
                                if let target = session.target {
                                    Text(String(format: "偏差 %.1f m", target.distance(from: fix.location)))
                                }
                            }.font(.callout.monospacedDigit()).textSelection(.enabled).padding(.horizontal, 8)
                        }
                    }
                    if session.phones.isEmpty { Text("未发现真机").foregroundStyle(.secondary) }
                    if !session.discoveryError.isEmpty { Text(session.discoveryError).foregroundStyle(.orange) }
                }
            }.navigationSplitViewColumnWidth(min: 190, ideal: 220, max: 310)
            .safeAreaInset(edge: .bottom) {
                Button { pairing = true } label: { Label("配对设备", systemImage: "plus") }.padding()
                    .popover(isPresented: $pairing) {
                        VStack(alignment: .leading, spacing: 14) {
                            Text("无线配对").font(.headline)
                            Text("iOS 27 及以上请连接同一 Wi-Fi，在 Device Hub 点 + → Pair Nearby Device，按提示确认信任并开启开发者模式。旧系统首次配对需要 USB。")
                            Button("打开 Device Hub") { pairing = false; Task { await session.pair() } }.buttonStyle(.borderedProminent)
                        }.padding().frame(width: 300)
                    }
            }
        } detail: {
            VStack(spacing: 0) {
                HStack(spacing: 0) {
                    map
                    Divider()
                    ScrollView { inspector.padding(18) }.frame(width: 290)
                }
                Divider()
                if showLog { console }
            }
        }
        .frame(minWidth: 920, minHeight: 650)
        .toolbar {
            Button("刷新设备", systemImage: "arrow.clockwise") { Task { await session.refresh() } }.disabled(session.refreshing)
            Button("控制台", systemImage: "terminal") { showLog.toggle() }
            Menu("更多操作", systemImage: "ellipsis.circle") {
                if session.debug == nil {
                    Button("重新安装并启动 RouteLab 调试") { showLog = true; session.start(probe) }.disabled(!session.canSend)
                } else {
                    Button("停止调试") { session.debug?.cancel() }
                }
            }.help("更多操作")
            SettingsLink { Label("设置", systemImage: "gearshape") }
        }
        .sheet(isPresented: $showSetup) {
            SetupGuide(session: session, finish: { showSetup = false })
                .frame(width: 620, height: 620)
                .onAppear { UserDefaults.standard.set(true, forKey: "setupCompleted") }
        }
        .task(id: showSetup) {
            guard !showSetup else { return }
            while !Task.isCancelled {
                await session.refresh()
                try? await Task.sleep(for: .seconds(6))
            }
        }
    }

    private var map: some View {
        MapReader { reader in
            Map(position: $camera) {
                ForEach(Landmark.sites) { site in
                    MapPolyline(coordinates: site.outline.map(display)).stroke(.teal, lineWidth: 4)
                    Annotation(site.id + " · GPX", coordinate: display(site.center)) {
                        Image(systemName: "sportscourt.fill").foregroundStyle(.teal)
                    }
                }
                if let point { Marker("选点", coordinate: display(point)).tint(.blue) }
                if let target = session.target { Marker("已发送", coordinate: display(target.coordinate)).tint(.orange) }
                if let fix = session.fix { Marker("实测", coordinate: display(fix.location.coordinate)).tint(.green) }
            }
            .onMapCameraChange { region = $0.region }
            .onAppear { if let site = Landmark.sites.first { show(site) } }
            .overlay(alignment: .bottom) {
                HStack {
                    ForEach(Landmark.sites) { site in
                        Button { show(site) } label: { Label(site.id, systemImage: "scope") }
                    }
                    Text("本地 GPX 参考线").font(.caption)
                }.padding(8).background(.regularMaterial, in: Capsule()).padding(.bottom, 32)
            }
            .onTapGesture { p in if let c = reader.convert(p, from: .local) { pick(c) } }
            .mapControls { MapZoomStepper(); MapCompass(); MapScaleView() }
            .overlay(alignment: .topLeading) {
                VStack(alignment: .leading, spacing: 10) {
                    HStack {
                        Image(systemName: "magnifyingglass")
                        TextField("搜索地点，按回车确认", text: $query).textFieldStyle(.plain).onSubmit(search)
                        if !query.isEmpty { Button("清空", systemImage: "xmark.circle.fill") { query = ""; search() }.labelStyle(.iconOnly).buttonStyle(.plain) }
                    }
                    if !searchStatus.isEmpty { Text(searchStatus).font(.caption) }
                    ForEach(matches, id: \.self) { item in
                        Button {
                            pick(item.location.coordinate); focus(item.location.coordinate); query = item.name ?? ""
                        } label: {
                            VStack(alignment: .leading) {
                                Text(item.name ?? "地点").fontWeight(.medium)
                                Text(item.address?.fullAddress ?? "").font(.caption).foregroundStyle(.secondary)
                            }.frame(maxWidth: .infinity, alignment: .leading).contentShape(Rectangle())
                        }.buttonStyle(.plain)
                    }
                }.padding(13).frame(maxWidth: 330).background(.regularMaterial, in: RoundedRectangle(cornerRadius: 16)).padding()
            }
        }
    }

    private func show(_ site: Landmark) {
        camera = .region(.init(center: display(site.center), latitudinalMeters: 330, longitudinalMeters: 330))
    }

    private var inspector: some View {
        VStack(alignment: .leading, spacing: 13) {
            Text("设置手机位置").font(.title2.bold())
            Label(session.phone?.name ?? "请先在左侧选择 iPhone", systemImage: "iphone")
            Picker("坐标系", selection: $gcj) { Text("WGS-84").tag(false); Text("GCJ-02").tag(true) }
                .pickerStyle(.segmented).labelsHidden().onChange(of: gcj) { old, _ in
                    if let a = Double(lat), let b = Double(lon) {
                        let pos = CLLocationCoordinate2D(latitude: a, longitude: b)
                        if CLLocationCoordinate2DIsValid(pos) { fill(old ? pos.fromGCJ : pos) }
                    }
                }
            Grid(alignment: .leading, verticalSpacing: 10) {
                GridRow { Text("纬度"); TextField("−90 … 90", text: $lat) }
                GridRow { Text("经度"); TextField("−180 … 180", text: $lon) }
            }.textFieldStyle(.roundedBorder).onSubmit { if let point { focus(display(point)) } }
            if point == nil { Text("点击地图或输入有效经纬度").foregroundStyle(.secondary) }
            Button { if let point { Task { await session.apply(point, probe: probe, confirm: confirmInstall) } } } label: {
                Text("将手机定位到这里").frame(maxWidth: .infinity)
            }.buttonStyle(.borderedProminent).controlSize(.large).disabled(point == nil || !session.canSend || session.needsClear)
            Button { Task { await session.clear() } } label: {
                Text("恢复真实定位").frame(maxWidth: .infinity)
            }.controlSize(.large).disabled(!session.canSend)
            if session.needsClear { Text("上次操作状态未知。重连后请先清除定位。").foregroundStyle(.orange) }
            Text(session.status).font(.callout)
            if let target = session.target { Text("目标  \(target.coordinate.label)").monospacedDigit() }
        }.textSelection(.enabled)
    }

    private var console: some View {
        VStack(spacing: 4) {
            HStack {
                Label("控制台", systemImage: "terminal")
                if session.stage != "未运行" { Text(session.stage).foregroundStyle(.secondary) }
                Spacer()
                Button("清空") { session.logs.removeAll() }
            }.padding(.horizontal).padding(.top, 6)
            ScrollView {
                Text(session.logs.isEmpty ? "等待设备或构建输出…" : session.logs.joined(separator: "\n"))
                    .font(.system(.caption, design: .monospaced)).textSelection(.enabled).frame(maxWidth: .infinity, alignment: .leading).padding(.horizontal)
            }.defaultScrollAnchor(.bottom)
        }.padding(.bottom, 10).frame(height: 145)
    }
}
