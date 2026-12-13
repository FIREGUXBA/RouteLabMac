import SwiftUI
import MapKit

@MainActor final class Lifecycle: NSObject, NSApplicationDelegate {
    let session = Session()
    func applicationShouldTerminateAfterLastWindowClosed(_ sender: NSApplication) -> Bool { true }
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
    @AppStorage("offsetMap") private var offset = true
    var body: some View {
        Form {
            Section("地图") {
                Toggle("大陆地区地图使用 GCJ-02 偏移", isOn: $offset)
                Text("适用于高德底图。若底图使用 WGS-84，请关闭。切换后请重新核对选点。")
                    .font(.caption).foregroundStyle(.secondary)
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
    @State private var mac = MacLocation()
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
    @State private var routeMode = false
    @State private var routes: [GPXRoute] = []
    @State private var segment = 0
    @State private var speed = 10.0
    @State private var simulationTime = Date()
    @State private var favoritesOnly = false
    private var route: GPXRoute? { routes.indices.contains(segment) ? routes[segment] : nil }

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
        let latest = session.latest
        let simulated = latest?.position(at: simulationTime)
        return MapReader { reader in
            Map(position: $camera) {
                if let fix = mac.location {
                    Annotation("此 Mac", coordinate: display(fix.coordinate), anchor: .center) {
                        Circle().fill(.blue).frame(width: 14, height: 14)
                            .overlay(Circle().stroke(.white, lineWidth: 2)).shadow(radius: 2)
                    }
                }
                ForEach(Landmark.sites) { site in
                    MapPolyline(coordinates: site.outline.map(display)).stroke(.teal, lineWidth: 4)
                    Annotation(site.id + " · GPX", coordinate: display(site.center)) {
                        Image(systemName: "sportscourt.fill").foregroundStyle(.teal)
                    }
                }
                if routeMode, let route {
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
            .onAppear { if let site = Landmark.sites.first { show(site) } }
            .onTapGesture { p in if !routeMode, let c = reader.convert(p, from: .local) { pick(c) } }
            .mapControls { MapZoomStepper(); MapCompass(); MapScaleView() }
            .overlay(alignment: .bottomTrailing) {
                VStack(spacing: 8) {
                    Button {
                        if let latest { withAnimation { focus(display(latest.position(at: Date()))) } }
                    } label: {
                        Image(systemName: "iphone").font(.system(size: 17, weight: .semibold))
                            .foregroundStyle(latest == nil ? Color.secondary : .orange)
                            .frame(width: 36, height: 36).contentShape(Circle())
                    }.buttonStyle(.plain).glassEffect(.regular.interactive(), in: .circle)
                        .disabled(latest == nil).accessibilityLabel("定位到 iPhone 模拟位置")
                        .help(latest == nil ? "当前设备尚无定位记录" : "定位到 iPhone 模拟位置")
                    macLocationButton
                }.padding(.trailing, 10).padding(.bottom, 92)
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

    private var macLocationButton: some View {
        Button { mac.request() } label: {
            ZStack {
                if mac.loading { ProgressView().controlSize(.small) }
                else { Image(systemName: "location.fill").font(.system(size: 16)).foregroundStyle(Color.accentColor) }
            }.frame(width: 36, height: 36).contentShape(Circle())
        }
        .buttonStyle(.plain).glassEffect(.regular.interactive(), in: .circle)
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

    private func show(_ site: Landmark) {
        camera = .region(.init(center: display(site.center), latitudinalMeters: 330, longitudinalMeters: 330))
    }

    private var inspector: some View {
        VStack(alignment: .leading, spacing: 13) {
            Text("设置手机位置").font(.title2.bold())
            Label(session.phone?.name ?? "请先在左侧选择 iPhone", systemImage: "iphone")
            Picker("定位模式", selection: $routeMode) {
                Text("静态定位").tag(false)
                Text("轨迹定位").tag(true)
            }.pickerStyle(.segmented).labelsHidden().disabled(session.busy)
                .onChange(of: routeMode) { _, enabled in
                    if enabled { fitRoute() } else if let point { focus(display(point)) }
                }
            if routeMode {
                RouteControls(session: session, routes: $routes, segment: $segment, speed: $speed, fit: fitRoute)
                    .onChange(of: route?.id) { fitRoute() }
            } else { staticControls }
            if session.activeRoute != nil {
                Label("已发送轨迹", systemImage: "checkmark.circle.fill").foregroundStyle(.green)
            }
            if !session.status.isEmpty { Text(session.status).font(.callout) }
            Divider()
            historyList
        }.textSelection(.enabled)
    }

    private func overlaps(_ a: CLLocationCoordinate2D, _ b: CLLocationCoordinate2D?) -> Bool {
        guard let b else { return false }
        return abs(a.latitude - b.latitude) < 0.000001 && abs(a.longitude - b.longitude) < 0.000001
    }

    private var historyList: some View {
        let items = session.history.entries.filter { $0.device == session.selected && (!favoritesOnly || $0.favorite) }
        return VStack(alignment: .leading, spacing: 10) {
            Picker("定位记录", selection: $favoritesOnly) {
                Text("定位历史").tag(false)
                Text("收藏").tag(true)
            }.pickerStyle(.segmented).labelsHidden()
            if let error = session.history.error { Text(error).foregroundStyle(.orange) }
            if items.isEmpty {
                Text(favoritesOnly ? "点击记录旁的星标收藏" : "成功发送后，定位记录会显示在这里")
                    .font(.callout).foregroundStyle(.secondary)
            }
            LazyVStack(spacing: 8) {
                ForEach(items) { item in
                    HStack(spacing: 6) {
                        Button { preview(item) } label: {
                            VStack(alignment: .leading, spacing: 5) {
                                Text(item.name).lineLimit(1).truncationMode(.middle).font(.callout.weight(.medium))
                                HStack(spacing: 4) {
                                    Image(systemName: item.kmh == nil ? "mappin" : "point.topleft.down.to.point.bottomright.curvepath")
                                    if let kmh = item.kmh { Text(String(format: "%.1f km/h", kmh)) }
                                    Text(item.sent.formatted(.dateTime.month().day().hour().minute().second()))
                                }.font(.caption).foregroundStyle(.secondary)
                            }.frame(maxWidth: .infinity, alignment: .leading).contentShape(Rectangle())
                        }.buttonStyle(.plain).disabled(session.busy).help("在地图预览并填入定位设置")
                        Button { session.history.toggle(item.id) } label: {
                            Image(systemName: item.favorite ? "star.fill" : "star")
                                .foregroundStyle(item.favorite ? Color.orange : .secondary).frame(width: 24, height: 28)
                        }.buttonStyle(.plain).help(item.favorite ? "取消收藏" : "收藏定位")
                    }.padding(9).background(.quaternary.opacity(0.55), in: RoundedRectangle(cornerRadius: 10))
                }
            }
        }
    }

    private func preview(_ entry: LocationEntry) {
        if let kmh = entry.kmh, let last = entry.samples.last {
            routes = [GPXRoute(name: entry.name, points: entry.samples.map(\.coordinate), meters: last.meters)]
            segment = 0
            speed = kmh
            routeMode = true
            fitRoute()
        } else if let point = entry.samples.first?.coordinate {
            routeMode = false
            fill(point)
            focus(display(point))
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

    @ViewBuilder private var staticControls: some View {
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
            Button { if let point { Task { await session.locate(point) } } } label: {
                Text("将手机定位到这里").frame(maxWidth: .infinity)
            }.buttonStyle(.borderedProminent).controlSize(.large).disabled(point == nil || !session.canSend)
    }

    private var console: some View {
        VStack(spacing: 4) {
            HStack {
                Label("控制台", systemImage: "terminal")
                Spacer()
                Button("清空") { session.logs.removeAll() }
            }.padding(.horizontal).padding(.top, 6)
            ScrollView {
                Text(session.logs.isEmpty ? "等待设备操作…" : session.logs.joined(separator: "\n"))
                    .font(.system(.caption, design: .monospaced)).textSelection(.enabled).frame(maxWidth: .infinity, alignment: .leading).padding(.horizontal)
            }.defaultScrollAnchor(.bottom)
        }.padding(.bottom, 10).frame(height: 145)
    }
}
