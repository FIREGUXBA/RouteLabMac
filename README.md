# RouteLabMac

Mac 端需要完整 Xcode。以 Xcode 27.2、iOS 27 为主要环境。每台 Mac 在 Xcode 设置中选择命令行工具，首次运行完成组件安装，并登录用于真机签名的开发账号。`xcrun devicectl device simulate location --help` 应列出 `coordinate` 和 `clear`。

## 构建及分发

在仓库根目录运行以下命令，或直接打开 `RouteLabMac/RouteLabMac.xcodeproj`。

```sh
xcodebuild -project RouteLabMac/RouteLabMac.xcodeproj -scheme RouteLabMac \
  -configuration Release -destination 'generic/platform=macOS' -derivedDataPath .build/Mac build
open .build/Mac/Build/Products/Release/RouteLabMac.app
```

把整个 `.app` 拷贝到其他 Mac。默认使用临时签名，未做 Developer ID 公证。系统要求验证开发者时，可在目标 Mac 从源码构建。`embed.sh` 在构建时复制相邻的 iOS 工程，运行时会把内置副本展开到 `~/Library/Caches/com.routelab.mac/Build/Probe`。不要直接编辑缓存。开发时可在设置中选择其他 `RouteLab.xcodeproj`，要求包含 `RouteLab` Scheme 和同名产品。

临时签名会随构建内容变化，导致旧授权无法匹配新版本。已有 Apple Development 证书的开发机可在 `RouteLabMac/Signing.local.xcconfig` 中设置 `CODE_SIGN_IDENTITY = Apple Development` 和 `DEVELOPMENT_TEAM = 你的团队 ID`，保持本机签名身份稳定。该文件不提交到 Git。首次更换签名后，若「App 管理」开关已开但未显示就绪，请在系统设置中移除旧条目，再添加当前运行的应用并开启授权。

## 首次启动与权限

每台 Mac 的当前用户首次打开时显示一次引导。以后直接进入主界面，已完成旧版引导的用户升级后也不会再次弹出。点击工具栏齿轮或按 `⌘,`，在「设置 → 权限与配置」中查看权限、检查 Xcode 和配对设备。「通用」保留地图、签名与工程选项。

应用会检查 Xcode 版本、首次安装状态，以及 `devicectl` 是否支持设置和清除定位。点「查找设备」可手动扫描，点「进入主界面」后开始自动刷新。未完成配置也能先看地图。

**先配置 App 管理。** 点击「打开 App 管理」直达「系统设置 → 隐私与安全 → App 管理」，开启 **RouteLabMac** 的开关。只开启「终端」不会给从访达启动的 RouteLabMac 授权。如果列表中没有 RouteLabMac，点「在访达中显示应用」，再用设置页的「+」添加该 `.app`。按系统提示完成验证，如需重启，请重新打开应用并重试之前的操作。

此权限允许应用更新或删除其他 Mac 应用。运行 Xcode 工具时 macOS 可能要求此权限。打开引导或从系统设置切回应用时会自动检查，确认允许后卡片收起说明并显示绿色「已就绪」。检查只读取当前应用的授权，不会更改系统开关。由于 macOS 未提供公开查询接口，本地版使用系统私有框架 TCC 的预检接口。若系统版本不支持自动检查，请在系统设置中手动确认。

| 使用场景 | 需要确认的事项 |
| --- | --- |
| Wi-Fi 连接 | 如 macOS 询问本地网络访问，请允许。曾拒绝时，前往「系统设置 → 隐私与安全 → 本地网络」，打开对应应用的开关，再查找设备。 |
| USB 连接 | 部分 Mac 会询问是否允许配件连接，确认连接的是自己的 iPhone 后允许。 |
| 安装调试应用 | 在 Xcode 登录开发账号。首次签名时，钥匙串可能询问是否允许 `codesign` 使用签名私钥。 |
| 选择自定义工程 | 如果工程位于桌面、文稿等受保护目录，按提示允许访问该目录。使用内置工程无需额外授权。 |
| 查看实测坐标 | 在 iPhone 上允许 RouteLab 在使用期间访问位置。Mac 无需开启定位服务。 |

本工具无需辅助功能、屏幕录制、完全磁盘访问权限，也无需预先打开 Mac 的「开发者工具」隐私开关。iPhone 的「开发者模式」需在手机上单独开启。

按 [Apple 本地网络隐私说明（TN3179）](https://developer.apple.com/documentation/technotes/tn3179-understanding-local-network-privacy)，系统根据实际网络访问决定是否提示。设备列表显示 Xcode 报告的发现与连接状态，无法直接判断本地网络授权。没有弹窗时可以继续，未发现设备时还需检查配对和网络。

## 连接与使用

1. iOS 27 及以上可在同一 Wi-Fi 下点击「配对设备」，由 [Device Hub](https://developer.apple.com/documentation/xcode/managing-your-simulated-and-physical-devices-in-device-hub) 的 `+ → Pair Nearby Device` 完成首次配对。在手机上确认信任、开启开发者模式。旧系统首次配对需要 USB。iOS 工程最低版本为 26.5，定位能力取决于设备和 Xcode。
2. 从左侧选中手机。「已发现」表示可尝试连接。点击地图、搜索地点或输入纬度和经度。默认按大陆高德底图处理，支持切换手动输入坐标系。使用 WGS-84 底图时请在设置中关闭偏移。中国大陆边界附近的矩形范围近似可能有误差。九里、江夏快捷入口显示本地 GPX 参考线，仅用于选点。
3. 确认设备和坐标，点「将手机定位到这里」。发送前会按 Bundle ID 检查该手机是否已安装 RouteLab。未安装时点「安装并应用定位」，Mac 会构建、签名、安装并复查，成功后自动发送选点。取消或检查失败时不会发送。安装后无需启动手机上的 App。签名设置在「设置 → 通用」，留空沿用工程配置。
4. 操作结束点「恢复真实定位」，无需检查安装状态。退出或换设备时自动清除本次已设置的定位。若断线、意外退出或命令失败，重新连接后先手动清除。Xcode 的模拟定位可能持续到清除成功。
5. 如需实测值，在工具栏「更多操作」中选择「重新安装并启动 RouteLab 调试」。首次在手机上允许定位并保持前台。收到 `ROUTE_FIX` 后，左侧所选设备下方显示实测坐标、回报来源和时间。已设置目标时还会显示定位偏差。调试进度在控制台显示，可通过同一菜单停止调试。停止调试会向进程转发终止信号，定位单独清除。

工具不保存坐标历史或控制台日志。设置和未确认清除的设备标识保存在本机偏好设置。构建缓存由 Xcode 管理。

## 本地检查

以下检查使用模拟的设备命令，不会修改手机定位。

```sh
mkdir -p .build
swiftc RouteLab/RouteLab/MapCoordinates.swift RouteLabMac/RouteLabMac/{Devices,Session,Tools}.swift \
  scripts/check_mac_session.swift -o .build/check_mac_session
.build/check_mac_session
```
