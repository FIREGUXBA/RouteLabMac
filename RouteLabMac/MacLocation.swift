import CoreLocation
import Observation

@MainActor @Observable final class MacLocation: NSObject, @preconcurrency CLLocationManagerDelegate {
    @ObservationIgnored private lazy var manager = CLLocationManager()
    private(set) var location: CLLocation?
    private(set) var loading = false
    private(set) var denied = false
    private(set) var authorized = false
    private(set) var attempts = 0
    var error: String?
    /// 启动时的自动定位只负责移动地图，失败时不打断操作。
    private var quiet = false

    func request(quiet: Bool = false) {
        guard !loading else { return }
        self.quiet = quiet
        loading = true
        attempts += 1
        location = nil
        denied = false
        manager.delegate = self
        manager.desiredAccuracy = kCLLocationAccuracyBest
        // On macOS, requesting a location prompts for access on first use.
        manager.requestWhenInUseAuthorization()
        manager.requestLocation()
    }

    func locationManager(_ manager: CLLocationManager, didUpdateLocations locations: [CLLocation]) {
        loading = false
        authorized = true
        guard let fix = locations.last, fix.horizontalAccuracy >= 0 else {
            if !quiet { error = "暂时无法确定这台 Mac 的位置，请稍后重试。" }
            return
        }
        location = fix
    }

    func locationManagerDidChangeAuthorization(_ manager: CLLocationManager) {
        let status = manager.authorizationStatus
        authorized = status == .authorized || status == .authorizedAlways
        denied = status == .denied || status == .restricted
        // 授权状态在首次询问后会回调，此时再发起定位。
        if authorized && !loading && location == nil { request(quiet: quiet) }
    }

    func locationManager(_ manager: CLLocationManager, didFailWithError failure: Error) {
        loading = false
        denied = (failure as? CLError)?.code == .denied
        guard !quiet else { return }
        error = denied ? "请在「系统设置 → 隐私与安全 → 定位服务」中允许 RouteLabMac 使用位置。" : "请检查 Wi-Fi 连接后重试。"
    }
}
