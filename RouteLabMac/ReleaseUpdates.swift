import SwiftUI
import Sparkle
import Combine

@MainActor @Observable final class ReleaseUpdates {
    static let page = URL(string: "https://github.com/FIREGUXBA/RouteLabMac/releases")!
    let current = Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String ?? "—"
    private let controller: SPUStandardUpdaterController
    @ObservationIgnored private var observation: AnyCancellable?
    private(set) var canCheck = false
    var automatic: Bool {
        didSet { controller.updater.automaticallyChecksForUpdates = automatic }
    }

    init() {
        let defaults = UserDefaults.standard
        if defaults.object(forKey: "SUEnableAutomaticChecks") == nil,
           let previous = defaults.object(forKey: "autoUpdates") as? Bool {
            defaults.set(previous, forKey: "SUEnableAutomaticChecks")
        }
        let driver = SPUStandardUpdaterController(startingUpdater: true, updaterDelegate: nil, userDriverDelegate: nil)
        controller = driver
        automatic = driver.updater.automaticallyChecksForUpdates
        observation = driver.updater.publisher(for: \.canCheckForUpdates)
            .sink { [weak self] in self?.canCheck = $0 }
    }

    func check() { controller.checkForUpdates(nil) }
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
                Button("检查更新…") { updates.check() }
                    .buttonStyle(SecondaryAction()).disabled(!updates.canCheck)
            }
        }
    }
}
