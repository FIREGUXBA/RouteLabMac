<p align="center">
  <img src="RouteLabMac/Assets.xcassets/AppIcon.appiconset/icon_256x256.png" width="112" height="112" alt="RouteLabMac 应用图标">
</p>

<h1 align="center">RouteLabMac</h1>

<p align="center">
  在 Mac 上为 iPhone 真机模拟位置。选一个地点，规划一条步行路线，或用 GPX 重现移动与停留。
</p>

<p align="center">
  <a href="https://github.com/FIREGUXBA/RouteLabMac/releases/latest/download/RouteLabMac.dmg"><strong>下载最新版 DMG</strong></a> ·
  <a href="https://github.com/FIREGUXBA/RouteLabMac/releases">发布记录</a> ·
  <a href="#快速开始">快速开始</a> ·
  <a href="#轨迹回放">轨迹回放</a> ·
  <a href="#本地开发">本地开发</a> ·
  <a href="https://github.com/FIREGUXBA/RouteLabMac/issues">反馈问题</a>
</p>

## 快速开始

准备一台运行 **macOS 26.0 或更高版本**的 Mac 和一部用于测试的 iPhone。即使从 DMG 安装，也需要完整的 [Xcode](https://apps.apple.com/app/id497799835)（建议使用 Xcode 27），因为 RouteLabMac 通过 Xcode 自带的 `devicectl` 向真机发送模拟位置。

1. **安装应用。** 打开下载的 DMG，将 RouteLabMac 拖到「应用程序」。首次打开 Xcode 时，接受许可并完成组件安装。
2. **检查开发工具。** 在 Xcode → Settings → Locations → Command Line Tools 中选中已安装的 Xcode。打开 RouteLabMac，在配置向导中点「重新检查」，通过后点「进入主界面」。以后可从「设置 → 权限与配置」重新检查。
3. **配对 iPhone。** 解锁手机，选择一种连接方式，按提示信任这台 Mac。
   - 用 **USB** 数据线连接手机，在 Xcode 中确认已识别这部 iPhone。iOS 27 之前的版本首次配对需要 USB。
   - iOS 27 及以上版本也可通过 **Wi-Fi** 首次配对。让两台设备加入同一 Wi-Fi，在 RouteLabMac 左侧点「配对设备 → 打开 Device Hub」，再从 [Device Hub](https://developer.apple.com/documentation/xcode/managing-your-simulated-and-physical-devices-in-device-hub) 侧边栏选择「+ → Pair Nearby Device…」。
4. **开启开发者模式。** 开始配对后，在 iPhone 的「设置 → 隐私与安全性」中开启[开发者模式](https://developer.apple.com/documentation/xcode/enabling-developer-mode-on-a-device)，重启后确认启用。
5. **发送一个测试位置。** 在左侧确认选中目标 iPhone，选择「静态定位」。搜索地点、点击地图或依次输入纬度和经度，点「将手机定位到这里」。看到「已发送模拟位置」后，在 iPhone 的地图或待测应用里核对结果。
6. **结束测试。** 保持连接，点「恢复到默认定位」，等到出现「已恢复默认定位」再断开设备。

> [!IMPORTANT]
> 模拟位置可能影响同一部 iPhone 上的其他应用。切换设备、清除历史或退出 RouteLabMac 都不会发送恢复命令。若中途断开，请重新连接并选中原设备，再点「恢复到默认定位」。

## 轨迹回放

切换到「轨迹定位」，选择路线来源。发送前可以点「查看全程」检查起终点和路线，核对预计用时后点「开始模拟」。

| 路线来源 | 操作 | 播放方式 |
| --- | --- | --- |
| 地图选点 | 按行进顺序在地图上选至少两个点。首尾是起点和终点，中间的点自动成为途经点。MapKit 会分段规划步行路线。 | 输入时速或每公里配速，两者自动换算。例如 `10 km/h` 对应每公里 `6:00`。 |
| GPX 文件 | 点「导入 GPX…」。多段文件可选择「轨迹段」，点「撤销导入，返回地图选点」可继续编辑原先的路线。 | 选择「指定配速」匀速回放，或用「原始节奏」重现变速和停留。 |
| 历史与收藏 | 点击当前设备的记录，预览上次发送的位置或轨迹。常用记录可点星标收藏。 | 轨迹会带回上次的播放设置，确认后再发送。 |

地图上的橙色「iPhone · 估算」标记由 Mac 根据发送时间和轨迹推算。验证实际定位效果时，请以 iPhone 上的待测应用为准。轨迹到达终点后，仍需点「恢复到默认定位」结束测试。

### GPX 时间戳如何影响回放

导入时优先读取轨迹段 `trkseg`，其次是路线 `rte`，最后是航点 `wpt`。一条轨迹至少需要两个不同的有效坐标。如果文件没有轨迹段和路线，且仅含一个 `wpt`，应用会自动切换到静态定位。

- **每个点都有时间戳且严格递增**时，「原始节奏」按记录的时间间隔播放。
- **所有点都没有时间戳**时，可在「原始节奏」中指定采样间隔。例如每 5 秒记录一个点，就选「5 秒/点」。
- **部分时间戳缺失、无法解析或顺序异常**时，只能使用「指定配速」。

在「原始节奏」下可以调节播放倍率。轨迹发送后，新的倍率要等到点击「重新播放轨迹」才会生效，回放会从起点开始。

<details>
<summary>试一试 · 用 30 秒的 GPX 验证途中停留</summary>

将下面的内容保存为 `pause.gpx`，导入后选择「原始节奏」。在 `1.0×` 下，前 10 秒向北移动，接着原地停留 10 秒，最后继续向北移动 10 秒。改为 `2.0×` 后，预计用时应变为 15 秒。

```xml
<?xml version="1.0" encoding="UTF-8"?>
<gpx version="1.1" creator="RouteLabMac" xmlns="http://www.topografix.com/GPX/1/1">
  <trk>
    <trkseg>
      <trkpt lat="37.7700" lon="-122.4700"><time>2026-01-01T00:00:00Z</time></trkpt>
      <trkpt lat="37.7702" lon="-122.4700"><time>2026-01-01T00:00:10Z</time></trkpt>
      <trkpt lat="37.7702" lon="-122.4700"><time>2026-01-01T00:00:20Z</time></trkpt>
      <trkpt lat="37.7704" lon="-122.4700"><time>2026-01-01T00:00:30Z</time></trkpt>
    </trkseg>
  </trk>
</gpx>
```

</details>

## 常见问题

| 现象 | 处理方法 |
| --- | --- |
| macOS 无法验证下载的应用 | 先确认文件来自本项目的 GitHub Releases，再按 [Apple 的安全提示](https://support.apple.com/zh-cn/102445)处理。 |
| Xcode 检查未通过 | 在终端运行 `xcrun devicectl device simulate location --help`，确认列出了 `coordinate`、`route` 和 `clear`。若缺少命令，更新 Xcode 并检查 Command Line Tools 的选择。 |
| 左侧显示「未发现真机」 | 先用 USB 连接并解锁 iPhone，确认 Xcode 能识别设备。若只在 Wi-Fi 下失败，检查两端网络和 Mac 的「本地网络」权限。设备列表只显示 iPhone 真机。 |
| 手动输入的坐标与地图标记有偏移 | 在「设置 → 通用」中按坐标来源选择 WGS-84 或 GCJ-02。如果底图使用 WGS-84，请关闭「大陆地区地图使用 GCJ-02 偏移」。导入的 GPX 坐标始终按 WGS-84 解析。 |
| 找不到步行路线 | 检查网络后点「重试」。若同一路段仍然失败，删除对应的点，在附近可步行的道路上重新选点。 |
| 命令超时或设备状态未知 | 点击提示旁的信息按钮查看详情。恢复连接后，先在原设备上恢复默认定位，再重新测试。 |

## 权限与数据

- **定位服务**用于在地图上显示这台 Mac 的位置。拒绝后仍可手动选点。无线发现设备需要访问**本地网络**，使用 USB 可跳过此项。
- **App 管理**允许应用更新或删除其他 Mac 应用。运行 Xcode 工具时，系统可能请求这项权限。可在「系统设置 → 隐私与安全」中管理授权。
- **本地记录**保存在 `~/Library/Application Support/com.routelab.mac/`。`locations.plist` 包含设备标识、坐标、轨迹和收藏状态。清除定位历史会删除相应的收藏记录，`placenames.json` 中的地名和保留四位小数的经纬度仍会留在 Mac 上。
- **网络请求**包括通过 MapKit 搜索地点、查询地名和规划路线。应用使用 [Sparkle](https://github.com/sparkle-project/Sparkle) 检查 GitHub 正式版更新，可在「设置 → 通用」中关闭自动检查。

## 本地开发

```sh
git clone https://github.com/FIREGUXBA/RouteLabMac.git
cd RouteLabMac
open RouteLabMac.xcodeproj
```

等待 Xcode 通过 Swift Package Manager 解析依赖，选择 `RouteLabMac` 方案和 `My Mac`，按 `⌘R` 运行。[Mac.xcconfig](Mac.xcconfig) 默认使用临时签名（ad hoc），本地构建无需开发者证书。如需覆盖签名设置，可在仓库根目录创建 `Signing.local.xcconfig`，该文件已被 Git 忽略。

在仓库根目录执行 [`./build.sh`](build.sh) 可构建 Release 版并验证应用签名。产物为 `build/Release/RouteLabMac.app`、`build/RouteLabMac.dmg` 和 `build/RouteLabMac.zip`。

### 运行检查

以下命令适用于 macOS 的 zsh 或 Bash，无需连接 iPhone。三组检查覆盖设备与会话、步行路线规划、GPX 解析与回放。每组通过后会输出 `PASS`。

```bash
(
  set -e
  mkdir -p .build/checks
  for test in scripts/check_*.swift; do
    bin=".build/checks/$(basename "$test" .swift)"
    xcrun swiftc Shared/MapCoordinates.swift \
      RouteLabMac/{Devices,GPX,LocationHistory,RoutePlanner,RoutePlayback,RouteRate,Session,Tools}.swift \
      "$test" -o "$bin"
    "$bin"
  done
)
```

### 代码导航

| 想了解的行为 | 从这里开始 |
| --- | --- |
| 主窗口、地图交互与配置向导 | [RouteLabMacApp.swift](RouteLabMac/RouteLabMacApp.swift) · [SetupGuide.swift](RouteLabMac/SetupGuide.swift) |
| 设备发现、发送与恢复定位 | [Devices.swift](RouteLabMac/Devices.swift) · [Session.swift](RouteLabMac/Session.swift) · [Tools.swift](RouteLabMac/Tools.swift) |
| 地图坐标转换与步行路线规划 | [MapCoordinates.swift](Shared/MapCoordinates.swift) · [RoutePlanner.swift](RouteLabMac/RoutePlanner.swift) |
| GPX 解析、回放时间轴与历史记录 | [GPX.swift](RouteLabMac/GPX.swift) · [RoutePlayback.swift](RouteLabMac/RoutePlayback.swift) · [LocationHistory.swift](RouteLabMac/LocationHistory.swift) |

### 版本发布

推送 `vX.Y.Z` 格式的标签会触发[发布工作流](.github/workflows/release.yml)。只有配置了仓库密钥 `SPARKLE_PRIVATE_KEY`，工作流才会构建并发布 DMG、ZIP 和 `appcast.xml`。未配置时，维护者需在持有签名密钥的 Mac 上手动发布。

[签名脚本](scripts/sign_update.sh) 为更新包和更新清单签名，[验签脚本](scripts/verify_update.swift) 使用 [Updates.plist](Updates.plist) 中的公钥校验两者。如果要独立发布自己的分支，请使用自己的签名密钥对，并同步调整更新源、脚本中的下载地址和[应用内的发布记录链接](RouteLabMac/ReleaseUpdates.swift)。

## 参与贡献

**报告问题**时，请先搜索 [Issues](https://github.com/FIREGUXBA/RouteLabMac/issues)。新建问题时附上 RouteLabMac、macOS、Xcode 和 iOS 版本，注明 USB 或 Wi-Fi 连接方式，并提供复现步骤、预期结果和实际提示。请隐去设备标识和私人位置。涉及 GPX 时，尽量提供能复现问题的最小示例。

**提交 Pull Request** 时，请说明行为变化和验证方法。修改轨迹或设备逻辑时，在 [scripts](scripts/) 中补充对应的检查用例。涉及真机的改动请注明实际测试过的系统与连接方式。

## 许可

仓库目前没有独立的 `LICENSE` 文件。复用或再分发代码前，请先与维护者确认授权范围。
