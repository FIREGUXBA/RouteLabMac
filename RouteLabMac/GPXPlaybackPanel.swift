import SwiftUI

/// GPX 两种播放方式共用里程和用时，切换时只替换分隔线下方的控件。
struct GPXPlaybackPanel<RateEditor: View>: View {
    let meters: Double
    let seconds: Int?
    let duration: TimeInterval?
    let inferred: Bool
    let busy: Bool
    @Binding var settings: RoutePlayback
    let fit: () -> Void
    @ViewBuilder let rateEditor: () -> RateEditor

    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var hoveringDistance = false
    @State private var hoveredStep: Int?

    var body: some View {
        VStack(spacing: 0) {
            columns {
                Button(action: fit) {
                    metric("查看全程", icon: "scope", number: meters / 1000,
                           text: String(format: "%.2f", meters / 1000), unit: "km", action: true)
                        .background(Color.accentColor.opacity(hoveringDistance ? 0.10 : 0),
                                    in: RoundedRectangle(cornerRadius: 10))
                        .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .onHover { hoveringDistance = $0 }
                .animation(reduceMotion ? nil : PanelMotion.change, value: hoveringDistance)
                .help("在地图上显示整条路线")
            } right: {
                metric("预计用时", icon: "clock", number: Double(seconds ?? 0),
                       text: seconds.map { String(format: "%02ld:%02ld:%02ld", $0 / 3600, $0 / 60 % 60, $0 % 60) } ?? "—")
            }
            Divider().padding(.horizontal, 12)
            ZStack(alignment: .top) {
                if settings.mode == .original, let duration {
                    original(average: meters * 3.6 / duration).transition(editorTransition)
                } else {
                    rateEditor().transition(editorTransition)
                }
            }
            .disabled(busy)
            .clipped()
        }
        .padding(.vertical, 4)
        .background(.quaternary.opacity(0.55), in: RoundedRectangle(cornerRadius: 16))
        .overlay { RoundedRectangle(cornerRadius: 16).strokeBorder(.primary.opacity(0.06)) }
    }

    // 错开淡入和淡出，避免输入框和新数值重叠。不要缩放原生控件。
    private var editorTransition: AnyTransition {
        if reduceMotion { return .identity }
        return .asymmetric(
            insertion: .opacity.combined(with: .offset(y: 4)).animation(.smooth(duration: 0.19).delay(0.07)),
            removal: .opacity.animation(.easeOut(duration: 0.1))
        )
    }

    private func columns<Left: View, Right: View>(@ViewBuilder left: () -> Left,
                                                  @ViewBuilder right: () -> Right) -> some View {
        HStack(spacing: 0) {
            left().frame(minWidth: 0, maxWidth: .infinity)
            Divider().frame(height: 28)
            right().frame(minWidth: 0, maxWidth: .infinity)
        }.padding(.horizontal, 5)
    }

    private func metric(_ title: String, icon: String, number: Double, text: String,
                        unit: String? = nil, action: Bool = false) -> some View {
        VStack(spacing: 4) {
            HStack(spacing: 4) {
                Image(systemName: icon).frame(width: 13).accessibilityHidden(true)
                Text(title)
            }
            .font(.system(size: 11, weight: .medium))
            .foregroundStyle(action ? Color.accentColor : Color.primary.opacity(0.72))
            HStack(alignment: .firstTextBaseline, spacing: 3) {
                rolling(text, value: number)
                    .font(.system(size: 16, weight: .semibold, design: .rounded))
                if let unit {
                    Text(unit).font(.system(size: 11, weight: .medium, design: .rounded))
                        .foregroundStyle(Color.primary.opacity(0.7))
                }
            }
            .lineLimit(1).minimumScaleFactor(0.75)
            .animation(reduceMotion ? nil : PanelMotion.change, value: number)
        }
        .frame(maxWidth: .infinity).padding(.vertical, 7)
        .accessibilityElement(children: .combine)
    }

    private func rolling(_ text: String, value: Double) -> some View {
        Text(text).monospacedDigit()
            .contentTransition(reduceMotion ? .identity : .numericText(value: value))
            .animation(reduceMotion ? nil : PanelMotion.change, value: value)
    }

    private func original(average: Double) -> some View {
        VStack(spacing: 0) {
            columns {
                metric("平均时速", icon: "speedometer", number: average,
                       text: RouteRate.speed.text(average), unit: "km/h")
            } right: {
                metric("平均配速", icon: "timer", number: 3600 / average,
                       text: RouteRate.pace.text(average), unit: "/km")
            }
            VStack(spacing: 8) {
                Divider()
                HStack {
                    Text("播放倍率")
                    Spacer(minLength: 4)
                    multiplier
                }
                if inferred {
                    HStack {
                        VStack(alignment: .leading, spacing: 2) {
                            Text("采样间隔")
                            Text("文件无时间戳")
                                .font(.caption).foregroundStyle(Color.primary.opacity(0.68))
                        }
                        Spacer(minLength: 4)
                        intervalMenu
                    }
                }
            }
            .font(.callout.weight(.medium))
            .padding(.horizontal, 12).padding(.bottom, 7)
        }
        .help("按时间轴安排定位点，保留变速和停留。手机系统上报的瞬时速度可能固定。")
    }

    private var multiplier: some View {
        HStack(spacing: 0) {
            adjust(-1)
            rolling(String(format: "%.1f×", settings.multiplier), value: settings.multiplier)
                .frame(maxWidth: .infinity)
            adjust(1)
        }
        .modifier(PlaybackControlStyle())
    }

    private func adjust(_ direction: Int) -> some View {
        let enabled = direction < 0 ? settings.multiplier > 0.5 : settings.multiplier < 3
        let label = direction < 0 ? "降低播放倍率" : "提高播放倍率"
        return Button {
            let next = Int((settings.multiplier * 10).rounded()) + direction
            if (5...30).contains(next) { settings.multiplier = Double(next) / 10 }
        } label: {
            Image(systemName: direction < 0 ? "minus" : "plus")
                .font(.system(size: 12, weight: .semibold))
                .frame(width: 24, height: 24)
                .background(Color.primary.opacity(hoveredStep == direction && enabled ? 0.14 : 0), in: Circle())
                .padding(3).contentShape(Circle())
        }
        .buttonStyle(.plain).buttonRepeatBehavior(.enabled)
        .disabled(!enabled).opacity(enabled ? 1 : 0.35)
        .onHover { hoveredStep = $0 ? direction : nil }
        .animation(reduceMotion ? nil : .easeOut(duration: 0.12), value: hoveredStep)
        .accessibilityLabel(label).accessibilityValue(String(format: "%.1f×", settings.multiplier))
        .help(label + "，按住连续调整")
    }

    private var intervalMenu: some View {
        Menu {
            Picker("采样间隔", selection: $settings.sampleInterval) {
                ForEach([0.2, 0.5, 1, 2, 3, 5, 10, 15, 30, 60], id: \.self) { interval in
                    Text(String(format: "%g 秒/点", interval)).tag(interval)
                }
            }.pickerStyle(.inline)
        } label: {
            rolling(String(format: "%g 秒/点", settings.sampleInterval), value: settings.sampleInterval)
                .frame(maxWidth: .infinity)
                .overlay(alignment: .trailing) {
                    Image(systemName: "chevron.up.chevron.down")
                        .font(.system(size: 10, weight: .semibold)).foregroundStyle(.secondary)
                        .padding(.trailing, 10)
                }
                .modifier(PlaybackControlStyle())
        }
        .menuStyle(.button).buttonStyle(.plain).menuIndicator(.hidden)
        .accessibilityLabel("采样间隔")
        .accessibilityValue(String(format: "%g 秒/点", settings.sampleInterval))
    }
}

private struct PlaybackControlStyle: ViewModifier {
    @State private var hovered = false
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    func body(content: Content) -> some View {
        content
            .font(.system(size: 13, weight: .semibold, design: .rounded))
            .frame(width: 110, height: 30)
            .background(Color.primary.opacity(hovered ? 0.15 : 0.09), in: Capsule())
            .overlay { Capsule().strokeBorder(Color.primary.opacity(0.08)) }
            .contentShape(Capsule())
            .onHover { hovered = $0 }
            .animation(reduceMotion ? nil : PanelMotion.change, value: hovered)
    }
}
