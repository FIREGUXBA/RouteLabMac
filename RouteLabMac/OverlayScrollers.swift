import SwiftUI

/// 把所在 `ScrollView` 的滚动条改成覆盖式：只在滚动时浮现在内容之上，不再占用内容宽度。
/// 放进 `ScrollView` 的内容里即可（会向上查找包住它的 `NSScrollView`）。
struct OverlayScrollers: NSViewRepresentable {
    func makeNSView(context: Context) -> NSView {
        let probe = NSView(frame: .zero)
        DispatchQueue.main.async { Self.apply(from: probe) }
        return probe
    }

    func updateNSView(_ nsView: NSView, context: Context) {
        DispatchQueue.main.async { Self.apply(from: nsView) }
    }

    private static func apply(from view: NSView) {
        var node: NSView? = view
        while let current = node {
            if let scroll = current as? NSScrollView {
                scroll.scrollerStyle = .overlay
                return
            }
            node = current.superview
        }
    }
}
