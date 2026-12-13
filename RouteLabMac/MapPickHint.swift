import SwiftUI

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
                VStack(spacing: 6) {
                    Label("点击地图选点", systemImage: "cursorarrow.click").font(.headline)
                    Button("不再提示") { optedOut = true }.buttonStyle(.link)
                }
                .padding(.horizontal, 18).padding(.vertical, 12)
                .animatedGlass(in: .rect(cornerRadius: 16), interactive: true)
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
