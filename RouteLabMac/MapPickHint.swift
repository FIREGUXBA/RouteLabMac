import SwiftUI

struct MapPickHint: View {
    @Environment(\.appearsActive) private var isKeyWindow
    @AppStorage("hideMapPickHint") private var optedOut = false
    @State private var visible = false
    @State private var deadline = ContinuousClock.now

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
                .glassEffect(.regular, in: .rect(cornerRadius: 16))
                .offset(y: -56)
            }
        }
        .offset(y: -60)
        .task(id: isKeyWindow && !optedOut) {
            guard isKeyWindow && !optedOut else { return }
            await waitForIdle()
        }
    }

    @MainActor private func waitForIdle() async {
        deadline = .now + .seconds(60)
        let events: NSEvent.EventTypeMask = [
            .mouseMoved, .leftMouseDown, .leftMouseUp, .rightMouseDown, .otherMouseDown,
            .leftMouseDragged, .rightMouseDragged, .otherMouseDragged,
            .keyDown, .scrollWheel, .magnify, .rotate, .swipe
        ]
        let monitor = NSEvent.addLocalMonitorForEvents(matching: events) { event in
            deadline = .now + .seconds(60)
            // 允许鼠标移到「不再提示」并完成点击。
            if visible && event.type != .mouseMoved && event.type != .leftMouseDown {
                DispatchQueue.main.async { visible = false }
            }
            return event
        }
        defer {
            if let monitor { NSEvent.removeMonitor(monitor) }
            visible = false
        }
        while !Task.isCancelled {
            do { try await Task.sleep(until: deadline, clock: .continuous) }
            catch { return }
            if ContinuousClock.now >= deadline {
                visible = true
                deadline = .now + .seconds(60)
            }
        }
    }
}
