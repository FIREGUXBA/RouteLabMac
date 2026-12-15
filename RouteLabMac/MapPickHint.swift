import SwiftUI

struct RoutePickHint: View {
    let count: Int
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    private var title: String {
        switch count {
        case 0: "点击地图，设置起点"
        case 1: "再点一下地图，设置终点"
        default: "继续点击地图，添加途经点"
        }
    }

    private var shortTitle: String {
        switch count {
        case 0: "点击地图选起点"
        case 1: "点击地图选终点"
        default: "点击地图加途经点"
        }
    }

    var body: some View {
        HStack(spacing: 7) {
            Image(systemName: "cursorarrow.click")
                .font(.system(size: 13, weight: .bold)).foregroundStyle(.white)
                .frame(width: 24, height: 24)
                .background(Color.accentColor, in: Circle())
                .symbolEffect(.bounce, options: .repeat(2), value: reduceMotion ? 0 : count)
            ViewThatFits(in: .horizontal) {
                Text(title).fixedSize()
                Text(shortTitle).minimumScaleFactor(0.85)
            }
            .font(.headline).lineLimit(1)
        }
        .padding(.leading, -6)
        .contentTransition(.interpolate)
        .allowsHitTesting(false)
        .accessibilityElement(children: .combine)
    }

}

struct MapPickHint: View {
    @Environment(\.appearsActive) private var isKeyWindow
    @AppStorage("hideMapPickHint") private var optedOut = false
    @State private var visible = false

    var body: some View {
        ZStack {
            if visible && isKeyWindow && !optedOut {
                Circle().fill(Color.accentColor)
                    .frame(width: 16, height: 16)
                    .overlay(Circle().stroke(.white, lineWidth: 2))
                    .background(Circle().fill(Color.accentColor.opacity(0.22)).padding(-7))
                    .shadow(radius: 2)
                    .allowsHitTesting(false)
                HStack(spacing: 10) {
                    Label("点击地图选点", systemImage: "cursorarrow.click").font(.headline)
                    Button("不再提示") { optedOut = true }.buttonStyle(.link)
                }
                .lineLimit(1).padding(.horizontal, 13).frame(height: MapFeedbackBar.height)
                .animatedGlass(in: .capsule, interactive: true)
                .offset(y: -56)
            }
        }
        .offset(y: -60)
        .task(id: isKeyWindow && !optedOut) {
            visible = false
            guard isKeyWindow && !optedOut else { return }
            do { try await Task.sleep(for: .seconds(10)) }
            catch { return }
            withAnimation(.smooth) { visible = true }
        }
    }
}
