import SwiftUI

struct MapFeedbackBar: View {
    static let height: CGFloat = 36
    static let spacing: CGFloat = 8
    let session: Session
    let planner: RoutePlanner
    let drawing: Bool
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var collapsed = false

    private enum Content: Equatable {
        case notice(UUID), failure(String), planning, hint(Int), none
    }

    private var content: Content {
        if let notice = session.notice { return .notice(notice.id) }
        guard drawing, !session.busy else { return .none }
        if let error = planner.error { return .failure(error) }
        if planner.planning { return .planning }
        if let active = session.activeRoute, active == planner.route?.id { return .none }
        return .hint(planner.stops.count)
    }

    var body: some View {
        let state = content
        let edits = drawing && (planner.canUndo || !planner.stops.isEmpty)
        let message = state != .none && !(collapsed && state == .hint(planner.stops.count) && planner.stops.count >= 3)
        let motion: Animation? = reduceMotion ? nil : .smooth(duration: 0.32)
        GlassEffectContainer(spacing: 4) {
            if message || edits {
                HStack(spacing: Self.spacing) {
                    if message {
                        feedback(state)
                            .padding(.horizontal, 12)
                            .frame(height: Self.height)
                            .animatedGlass(in: .capsule)
                            .transition(.opacity)
                    }
                    if edits {
                        RouteEditBar(planner: planner)
                            .disabled(session.busy)
                            .transition(.opacity.combined(with: .scale(scale: 0.9)))
                    }
                }
            }
        }
        .animation(motion, value: state)
        .animation(motion, value: edits)
        .animation(motion, value: collapsed)
        .animation(motion, value: planner.stops.isEmpty)
        .task(id: state) {
            collapsed = false
            guard case let .hint(count) = state, count >= 3 else { return }
            do { try await Task.sleep(for: .seconds(5)) } catch { return }
            collapsed = true
        }
    }

    @ViewBuilder private func feedback(_ state: Content) -> some View {
        switch state {
        case .notice(let id):
            if let notice = session.notice {
                MapNotice(notice: notice, dismiss: {
                    if session.notice?.id == id { session.notice = nil }
                }).id(id)
            }
        case .failure(let error): MapNotice(notice: .init(.failure, error), retry: planner.retry)
        case .planning: MapNotice(notice: .init(.progress, "正在规划步行路线…"))
        case .hint(let count): RoutePickHint(count: count)
        case .none: EmptyView()
        }
    }
}

struct MapNotice: View {
    let notice: Session.Notice
    var retry: (() -> Void)? = nil
    var dismiss: (() -> Void)? = nil
    @State private var details = false
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        HStack(spacing: 6) {
            ViewThatFits(in: .horizontal) {
                HStack(spacing: 8) {
                    switch notice.kind {
                    case .progress:
                        // 提示条切换时，原生 ProgressView 会反复更新尺寸约束，导致窗口崩溃。
                        Image(systemName: "progress.indicator")
                            .font(.system(size: 14))
                            .symbolEffect(.variableColor.iterative, options: .repeating, isActive: !reduceMotion)
                            .frame(width: 16, height: 16)
                            .accessibilityHidden(true)
                    case .success: Image(systemName: "checkmark.circle.fill").foregroundStyle(.green)
                    case .failure: Image(systemName: "exclamationmark.triangle.fill").foregroundStyle(.orange)
                    }
                    Text(notice.title).font(.headline).lineLimit(1)
                }.fixedSize()
                Text(notice.title).font(.callout.weight(.medium)).lineLimit(1).minimumScaleFactor(0.85)
            }.help(notice.title)
            if let retry {
                Button("重试", action: retry).buttonStyle(.bordered).controlSize(.small)
            }
            if !notice.detail.isEmpty {
                Button { details = true } label: {
                    Image(systemName: "info.circle").frame(width: 20, height: 22)
                }
                    .buttonStyle(.plain).fixedSize().help("查看详情").accessibilityLabel("查看详情")
                    .popover(isPresented: $details) {
                        ScrollView {
                            Text(notice.title + "\n\n" + notice.detail).textSelection(.enabled).font(.callout)
                                .frame(maxWidth: .infinity, alignment: .leading)
                        }.frame(width: 310).frame(maxHeight: 220).scrollBounceBehavior(.basedOnSize)
                            .padding(16)
                    }
            }
            if let dismiss, notice.kind != .progress {
                Button(action: dismiss) {
                    Image(systemName: "xmark.circle.fill").foregroundStyle(.secondary)
                        .frame(width: 22, height: 22).contentShape(Circle())
                }.buttonStyle(.plain).accessibilityLabel("关闭提示")
            }
        }
        .task(id: notice.id) {
            guard notice.kind == .success else { return }
            do { try await Task.sleep(for: .seconds(3)) } catch { return }
            dismiss?()
        }
    }
}
