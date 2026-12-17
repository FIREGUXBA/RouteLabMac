# RouteLabMac

Mac 端需要完整 Xcode。首次打开 Xcode 完成组件安装并选择命令行工具。`xcrun devicectl device simulate location --help` 应列出 `coordinate` 和 `route`。

## 构建及分发

在 RouteLabMac 仓库根目录运行以下命令，或直接打开 `RouteLabMac.xcodeproj`。

```sh
./build.sh
open build/Release/RouteLabMac.app
```

脚本始终使用自身所在目录，生成 `build/Release/RouteLabMac.app`、`build/RouteLabMac.dmg` 和 `build/RouteLabMac.zip`，编译缓存保存在 `.build/Mac/`。在 Xcode 中直接构建时，应用也会输出到项目内的 `build/Debug/` 或 `build/Release/`。

把整个 `.app` 拷贝到其他 Mac。默认使用临时签名，未做 Developer ID 公证。系统要求验证开发者时，可在目标 Mac 从源码构建。

临时签名会随构建内容变化，导致旧授权无法匹配新版本。已有 Apple Development 证书的开发机可在 `Signing.local.xcconfig` 中设置 `CODE_SIGN_IDENTITY = Apple Development` 和 `DEVELOPMENT_TEAM = 你的团队 ID`，保持本机签名身份稳定。该文件不提交到 Git。首次更换签名后，若「App 管理」开关已开但未显示就绪，请在系统设置中移除旧条目，再添加当前运行的应用并开启授权。

## 软件更新

从旧版升级时，先从 [GitHub Releases](https://github.com/FIREGUXBA/RouteLabMac/releases) 手动安装一次支持 Sparkle 的版本。将应用拖入「应用程序」后再打开，直接从只读 DMG 运行无法原地更新。未经 Apple 公证的应用可能需要在「系统设置 → 隐私与安全」中确认打开。

从应用菜单选择「检查更新…」，或在「设置 → 通用 → 软件更新」管理自动检查。默认每 6 小时检查一次，沿用旧版本的自动检查偏好。确认更新后，Sparkle 下载 ZIP、验签、安装并重启。它使用最新正式版的 `appcast.xml`，首次发布该文件之前检查会报错。

### 维护者发布

在 `Mac.xcconfig` 中递增 `MARKETING_VERSION`，使用三段数字版本。Sparkle 通过 `CFBundleVersion` 比较版本，同一版本重新发布时递增第四段构建号。使用本机登录钥匙串中的 Sparkle 账户 `com.routelab.mac` 生成签名。可向脚本传入 Markdown 发布说明文件作为第一个参数。

```sh
./build.sh
./scripts/sign_update.sh
```

将 `build/RouteLabMac.dmg`、`build/RouteLabMac.zip` 和 `build/appcast.xml` 一起上传到对应的 `v版本号` 正式版。签名后不要重新打包 ZIP 或修改清单。仓库内的 `Updates.plist` 只含公钥，请单独安全备份私钥，换机时需要同一把私钥。

使用 GitHub Actions 时，先在仓库 Actions Secrets 配置 `SPARKLE_PRIVATE_KEY`，值为 Sparkle `generate_keys --account com.routelab.mac -x` 导出的密钥文件内容。推送 `v主版本.次版本.修订号` 标签后，工作流会构建、签名、验证并创建正式版。未配置密钥时请使用本机发布流程。更新签名只验证更新来源和内容完整性，不能替代 Apple 公证。

## 首次启动与权限

每台 Mac 的当前用户首次打开时显示一次引导。以后直接进入主界面，已完成旧版引导的用户升级后也不会再次弹出。点击地图右上角齿轮或按 `⌘,`，在「设置 → 权限与配置」中查看权限、检查 Xcode 和配对设备。「通用」保留地图选项。

引导页会依次检查 App 管理、定位服务、Xcode 和本机网络，并显示实时状态。应用会检查 Xcode 版本、首次安装状态，以及 `devicectl` 是否支持静态定位和轨迹定位。点「查找设备」可手动扫描，点「进入主界面」后开始自动刷新。未完成配置也能先看地图。

**先配置 App 管理。** 点击「打开 App 管理」直达「系统设置 → 隐私与安全 → App 管理」，开启 **RouteLabMac** 的开关。只开启「终端」不会给从访达启动的 RouteLabMac 授权。如果列表中没有 RouteLabMac，点「在访达中显示应用」，再用设置页的「+」添加该 `.app`。按系统提示完成验证，如需重启，请重新打开应用并重试之前的操作。

此权限允许应用更新或删除其他 Mac 应用。运行 Xcode 工具时 macOS 可能要求此权限。打开引导或从系统设置切回应用时会自动检查，确认允许后卡片收起说明并显示绿色「已就绪」。检查只读取当前应用的授权，不会更改系统开关。由于 macOS 未提供公开查询接口，本地版使用系统私有框架 TCC 的预检接口。若系统版本不支持自动检查，请在系统设置中手动确认。

| 使用场景 | 需要确认的事项 |
| --- | --- |
| Wi-Fi 连接 | 如 macOS 询问本地网络访问，请允许。曾拒绝时，前往「系统设置 → 隐私与安全 → 本地网络」，打开对应应用的开关，再查找设备。 |
| USB 连接 | 部分 Mac 会询问是否允许配件连接，确认连接的是自己的 iPhone 后允许。 |
| 定位到此 Mac | 启动时自动请求一次位置权限并把地图移到 Mac 当前位置；也可点击地图右下角箭头随时重新定位。仅移动地图并显示蓝点，不会更改选点或发送手机定位。 |

本工具无需辅助功能、屏幕录制、完全磁盘访问权限，也无需预先打开 Mac 的「开发者工具」隐私开关。iPhone 的「开发者模式」需在手机上单独开启。

按 [Apple 本地网络隐私说明（TN3179）](https://developer.apple.com/documentation/technotes/tn3179-understanding-local-network-privacy)，系统根据实际网络访问决定是否提示。设备列表显示 Xcode 报告的发现与连接状态，无法直接判断本地网络授权。没有弹窗时可以继续，未发现设备时还需检查配对和网络。

## 连接与使用

1. iOS 27 及以上可在同一 Wi-Fi 下点击「配对设备」，由 [Device Hub](https://developer.apple.com/documentation/xcode/managing-your-simulated-and-physical-devices-in-device-hub) 的 `+ → Pair Nearby Device` 完成首次配对。在手机上确认信任、开启开发者模式。旧系统首次配对需要 USB。定位能力取决于设备和 Xcode。
2. 从左侧选中手机。「已发现」表示可尝试连接。点击地图、搜索地点或输入纬度和经度。在「设置 → 通用 → 地图」选择手动输入坐标系，默认 WGS-84，可切换为 GCJ-02。切换时会换算当前有效坐标并记住偏好。底图偏移单独配置，使用 WGS-84 底图时请关闭偏移。中国大陆边界附近的矩形范围近似可能有误差。
3. 右侧选择「静态定位」或「轨迹定位」。静态模式选点后点「将手机定位到这里」。轨迹模式可在地图上连续选点，也可以点「导入 GPX…」。预览路线并设置速度后，点「开始模拟」才会修改手机定位。Mac 直接发送模拟定位命令，无需安装或启动手机应用。手机实测位置不会回传。
4. 两种模式均可点击「恢复到默认定位」，停止模拟并让所选 iPhone 使用自身定位服务。成功后地图移除橙色手机标记，历史与收藏会保留。切换设备或退出应用不会自动恢复定位。

## 模拟位置与历史

地图左上角显示所选 iPhone 的名称、系统版本、连接方式和状态；右上角刷新按钮重新扫描设备。右下角橙色手机按钮跳转到所选 iPhone 最后成功发送的位置，蓝色箭头定位到 Mac。GPX 播放位置按发送时间和所选播放模式的时间轴估算，到达终点后停在终点。设备重启或其他工具修改位置后，标记仍代表本机最近一次发送记录，无法确认手机当前实测位置。

每次成功发送都会在右侧增加一条记录。标题显示该位置最近的地名（逆地理编码，单点记录才有；轨迹记录显示轨迹名），下方小字是实际发送的 WGS-84 坐标，右侧星标收藏或取消收藏，点记录可预览并重新填入坐标或轨迹和速度，确认发送后才会修改手机定位。发送时间和速度见悬停提示。记录按设备区分，包含坐标、轨迹点、速度、时间和收藏状态，保存在本机 `~/Library/Application Support/com.routelab.mac/locations.plist`；地名缓存保存在同目录的 `placenames.json`，查询时会先把坐标换算成 GCJ-02，因为 Apple 地图在中国大陆使用偏移坐标。

## 规划与导入轨迹

在「轨迹定位」下依次点击地图选择起点和终点。每多点一次，原终点变为途经点。Apple 地图会联网按顺序规划步行路线。点列表中的地点可定位到该点，点右侧的移除按钮可删除该点并重新连接路线。如果某段规划失败，点「重试」或重新选点。

选点后，地图顶部提示条右侧会出现撤销和清空按钮。提示收起后按钮仍可用，清空后点撤销可恢复整条路线。导入文件后点「撤销导入，返回地图选点」，即可恢复原来的地图视野和规划草稿。查看历史轨迹时点「返回地图选点」也可继续规划。

导入本机 WGS-84 GPX 时，优先读取轨迹段（`trkpt`），其次读取路线（`rtept`），最后读取航点（`wpt`）。多段文件可以单独选择轨迹段。只有一个航点的文件会切换到静态定位并填入坐标，点击发送后才会修改手机定位。

导入轨迹后可以切换两种播放方式。点击里程可查看全程。切换方式、更换轨迹或调整参数后，需要重新发送。

- **指定配速**默认开启。时速和配速联动，点击「慢一点」或「快一点」每次调整 0.1 km/h，按住可连续调整。也可以直接输入时速或每公里用时，例如 `5:30` 表示每公里 5 分 30 秒。此模式按累计距离匀速取点，忽略原文件的时间和停留。
- **原始节奏**按每个点相对于起点的时间安排位置，保留变速和停留。可在 0.5× 至 3× 间调节倍率。没有逐点时间戳时，默认按每秒一个点推算，可改选采样间隔。时间戳不完整、无效、重复或倒序时，仅允许指定配速。

两种模式都通过一次 `devicectl` 命令发送整条轨迹。程序按相同时间间隔重新采样，避免短航段在更新周期末尾额外等待。系统只能接收一个速度参数，程序按最长采样段设置该参数并留出 1% 的距离余量。实际位置变化由各点和间隔共同决定。读取系统瞬时速度的 App 可能显示固定值，特别是原始节奏模式。评估平均配速时建议比较一段时间内手机实际收到的坐标、累计距离和时间。

新记录会保留模式、配速、倍率、采样间隔和原文件的时间轴。旧 GPX 记录按原来保存的匀速打开，原文件中的时间戳需要重新导入才能恢复。地图手动选点仍使用原有的匀速播放。

## 本地检查

以下检查使用模拟的设备命令，不会修改手机定位。

```sh
mkdir -p .build
swiftc Shared/MapCoordinates.swift RouteLabMac/{Devices,GPX,RoutePlayback,LocationHistory,Session,Tools}.swift \
  scripts/check_mac_session.swift -o .build/check_mac_session
.build/check_mac_session
swiftc Shared/MapCoordinates.swift RouteLabMac/{Devices,GPX,RoutePlayback,LocationHistory}.swift \
  scripts/check_route_playback.swift -o .build/check_route_playback
.build/check_route_playback
swiftc Shared/MapCoordinates.swift RouteLabMac/{Devices,GPX,RoutePlanner,RouteRate}.swift \
  scripts/check_route_planner.swift -o .build/check_route_planner
.build/check_route_planner
```
