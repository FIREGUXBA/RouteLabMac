import SwiftUI

enum PanelMotion {
    static let layout = Animation.smooth(duration: 0.3)
    static let change = Animation.smooth(duration: 0.2)
    // 缩放会让 AppKit 输入框在转场中反复计算非整数高度约束。
    static let formReveal = AnyTransition.opacity.combined(with: .offset(y: -5))
    static let reveal = formReveal.combined(with: .scale(scale: 0.98, anchor: .top))
}

/// 主要交互：实心强调色胶囊，白色图标与文字。
/// 用于每个区域里用户最该点的那一个动作。
struct PrimaryAction: ButtonStyle {
    @Environment(\.isEnabled) private var isEnabled

    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .font(.callout.weight(.semibold))
            .foregroundStyle(isEnabled ? Color.white : Color.secondary)
            .padding(.horizontal, 18)
            .frame(minHeight: 40)
            .background(
                isEnabled ? Color.accentColor.opacity(configuration.isPressed ? 0.78 : 1) : Color.secondary.opacity(0.18),
                in: Capsule()
            )
            .contentShape(Capsule())
    }
}

/// 次要交互（带文字）：浅色胶囊，强调色图标与文字，不加描边。
struct SecondaryAction: ButtonStyle {
    @Environment(\.isEnabled) private var isEnabled

    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .font(.callout.weight(.medium))
            .foregroundStyle(isEnabled ? Color.accentColor : Color.secondary)
            .padding(.horizontal, 14)
            .frame(minHeight: 36)
            .background(
                isEnabled ? Color.accentColor.opacity(configuration.isPressed ? 0.24 : 0.12) : Color.secondary.opacity(0.12),
                in: Capsule()
            )
            .contentShape(Capsule())
    }
}

extension View {
    func animatedGlass<S: Shape>(in shape: S, interactive: Bool = false) -> some View {
        glassEffect(.regular.interactive(interactive), in: shape)
            .glassEffectTransition(.materialize)
    }

    /// 次要交互（纯图标）：玻璃圆钮配强调色图标。
    func iconAction() -> some View {
        buttonStyle(.plain)
            .foregroundStyle(Color.accentColor)
            .animatedGlass(in: .circle, interactive: true)
    }
}

// 以下两种样式只用于引导页（「权限与配置」）里的配置项按钮：
// 系统弹窗风格的圆角矩形，主要动作为实心蓝，其余为浅灰。

private let guideActionShape = RoundedRectangle(cornerRadius: 10, style: .continuous)

struct GuidePrimaryAction: ButtonStyle {
    @Environment(\.isEnabled) private var isEnabled

    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .font(.body)
            .foregroundStyle(isEnabled ? Color.white : Color.secondary)
            .padding(.horizontal, 16)
            .frame(minHeight: 36)
            .background(
                isEnabled ? Color.accentColor.opacity(configuration.isPressed ? 0.78 : 1) : Color.secondary.opacity(0.18),
                in: guideActionShape
            )
            .contentShape(guideActionShape)
    }
}

struct GuideSecondaryAction: ButtonStyle {
    @Environment(\.isEnabled) private var isEnabled

    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .font(.body)
            .foregroundStyle(isEnabled ? Color.primary : Color.secondary)
            .padding(.horizontal, 16)
            .frame(minHeight: 36)
            .background(
                isEnabled ? Color.secondary.opacity(configuration.isPressed ? 0.28 : 0.16) : Color.secondary.opacity(0.08),
                in: guideActionShape
            )
            .contentShape(guideActionShape)
    }
}
