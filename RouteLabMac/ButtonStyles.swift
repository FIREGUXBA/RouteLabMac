import SwiftUI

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
    /// 次要交互（纯图标）：玻璃圆钮配强调色图标。
    func iconAction() -> some View {
        buttonStyle(.plain)
            .foregroundStyle(Color.accentColor)
            .glassEffect(.regular.interactive(), in: .circle)
    }
}
