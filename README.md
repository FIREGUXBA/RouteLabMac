# RouteLabMac

Mac 端需要完整 Xcode。以 Xcode 27.2、iOS 27 为主要环境。每台 Mac 在 Xcode 设置中选择命令行工具，首次运行完成组件安装，并登录用于真机签名的开发账号。`xcrun devicectl device simulate location --help` 应列出 `coordinate` 和 `clear`。

## 构建及分发

在仓库根目录运行以下命令，或直接打开 `RouteLabMac/RouteLabMac.xcodeproj`。

```sh
xcodebuild -project RouteLabMac/RouteLabMac.xcodeproj -scheme RouteLabMac \
  -configuration Release -destination 'generic/platform=macOS' -derivedDataPath .build/Mac build
open .build/Mac/Build/Products/Release/RouteLabMac.app
```

把整个 `.app` 拷贝到其他 Mac。当前为本地临时签名，未做 Developer ID 公证。系统要求验证开发者时，可在目标 Mac 从源码构建。`embed.sh` 在构建时复制相邻的 iOS 工程，运行时会把内置副本展开到 `~/Library/Caches/com.routelab.mac/Build/Probe`。不要直接编辑缓存。开发时可在设置中选择其他 `RouteLab.xcodeproj`，要求包含 `RouteLab` Scheme 和同名产品。

## 首次使用

1. iOS 27 及以上可在同一 Wi-Fi 下点击「配对设备」，由 [Device Hub](https://developer.apple.com/documentation/xcode/managing-your-simulated-and-physical-devices-in-device-hub) 的 `+ → Pair Nearby Device` 完成首次配对。在手机上确认信任、开启开发者模式。旧系统首次配对需要 USB。iOS 工程最低版本为 26.5，定位能力取决于设备和 Xcode。
2. 从左侧选中手机。「已发现」表示可尝试连接。点击地图、搜索地点或输入纬度和经度。默认按大陆高德底图处理，支持切换手动输入坐标系。使用 WGS-84 底图时请在设置中关闭偏移。中国大陆边界附近的矩形范围近似可能有误差。九里、江夏快捷入口显示本地 GPX 参考线，仅用于选点。
3. 确认 WGS-84 发送坐标，点击「应用定位」。可直接换点，不需要启动 iOS 应用。操作结束点击「清除模拟定位」。退出或换设备时自动清除本次已设置的定位。若断线、意外退出或命令失败，重新连接后先手动清除。Xcode 的模拟定位可能持续到清除成功。
4. 如需查看实测值，在设置填写开发团队 ID 和唯一 Bundle ID，留空沿用工程签名。点击「构建并运行 / 重启」将用本机 Xcode 自动签名、安装并重启该标识的应用。首次在手机上允许定位并保持前台。工具用控制台读取 Debug 进程的 `ROUTE_FIX`，显示最近一次回报时间、坐标和目标偏差。命令成功与收到新采样分别显示。停止调试会向进程转发终止信号，定位单独清除。

工具不保存坐标历史或控制台日志。设置和未确认清除的设备标识保存在本机偏好设置。构建缓存由 Xcode 管理。

## 本地检查

以下检查使用模拟的设备命令，不会修改手机定位。

```sh
mkdir -p .build
swiftc RouteLab/RouteLab/MapCoordinates.swift RouteLabMac/RouteLabMac/{Devices,Session,Tools}.swift \
  scripts/check_mac_session.swift -o .build/check_mac_session
.build/check_mac_session
```
