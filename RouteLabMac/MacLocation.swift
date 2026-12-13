import CoreLocation
import Observation

@MainActor @Observable final class MacLocation: NSObject, @preconcurrency CLLocationManagerDelegate {
    @ObservationIgnored private lazy var manager = CLLocationManager()
    private(set) var location: CLLocation?
    private(set) var loading = false
    private(set) var denied = false
    var error: String?

    func request() {
        guard !loading else { return }
        loading = true
        location = nil
        denied = false
        manager.delegate = self
        manager.desiredAccuracy = kCLLocationAccuracyBest
        // On macOS, requesting a location prompts for access on first use.
        manager.requestLocation()
    }

    func locationManager(_ manager: CLLocationManager, didUpdateLocations locations: [CLLocation]) {
        loading = false
        guard let fix = locations.last, fix.horizontalAccuracy >= 0 else {
            error = "暂时无法确定这台 Mac 的位置，请稍后重试。"
            return
        }
        location = fix
    }

    func locationManager(_ manager: CLLocationManager, didFailWithError failure: Error) {
        loading = false
        denied = (failure as? CLError)?.code == .denied
        error = denied ? "请在「系统设置 → 隐私与安全 → 定位服务」中允许 RouteLabMac 使用位置。" : "请检查 Wi-Fi 连接后重试。"
    }
}
