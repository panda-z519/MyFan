import SwiftUI

/// 手动模式的档位：系统 / 静音 / 均衡 / 性能 / 全速。
/// “系统”把风扇交还 macOS 自动控制；其余档位把手动百分比设到对应位置并立即接管，
/// 滑块仍可继续微调。
struct ManualPresetPicker: View {
    @Binding var percent: Double
    let range: ClosedRange<Double>
    /// 当前是否由 macOS 自动控制（没有手动接管）。
    let isSystemControl: Bool
    var isDisabled = false
    var compact = false
    let selectSystem: () -> Void
    let applyManual: (Double) -> Void

    var body: some View {
        let selected = isSystemControl ? nil : ManualPreset.matching(percent: percent, in: range)
        HStack(spacing: 6) {
            chip(
                title: "manual.preset.system".localized,
                icon: .system,
                tint: Theme.HUD.violet,
                isSelected: isSystemControl,
                help: "manual.preset.system.help".localized,
                action: selectSystem
            )
            ForEach(ManualPreset.allCases) { preset in
                chip(
                    title: preset.label,
                    icon: preset.icon,
                    tint: tint(for: preset),
                    isSelected: preset == selected,
                    help: "\(preset.label) · \(AppFormatters.percent(preset.percent(in: range)))"
                ) {
                    applyManual(preset.percent(in: range))
                }
            }
        }
        .disabled(isDisabled)
        .opacity(isDisabled ? 0.5 : 1)
        .animation(Theme.Anim.spring, value: selected)
        .animation(Theme.Anim.spring, value: isSystemControl)
    }

    private func chip(
        title: String,
        icon: MyFanGlyph,
        tint: Color,
        isSelected: Bool,
        help: String,
        action: @escaping () -> Void
    ) -> some View {
        Button(action: action) {
            VStack(spacing: compact ? 3 : 5) {
                MyFanIcon(icon, size: compact ? 15 : 18)
                Text(title)
                    .font(.caption.weight(isSelected ? .semibold : .regular))
                    .lineLimit(1)
                    .minimumScaleFactor(0.7)
            }
            .foregroundStyle(isSelected ? tint : Theme.HUD.textSecondary)
            .frame(maxWidth: .infinity)
            .padding(.vertical, compact ? 7 : 10)
            .background(
                RoundedRectangle(cornerRadius: Theme.HUD.Radius.control, style: .continuous)
                    .fill(isSelected ? tint.opacity(0.14) : Color.white.opacity(0.05))
            )
            .overlay(
                RoundedRectangle(cornerRadius: Theme.HUD.Radius.control, style: .continuous)
                    .strokeBorder(isSelected ? tint.opacity(0.6) : Theme.HUD.cardStroke, lineWidth: 1)
            )
            .shadow(color: isSelected ? tint.opacity(0.3) : .clear, radius: 8)
            .contentShape(RoundedRectangle(cornerRadius: Theme.HUD.Radius.control, style: .continuous))
        }
        .buttonStyle(.plain)
        .help(help)
        .accessibilityLabel(title)
        .accessibilityAddTraits(isSelected ? [.isButton, .isSelected] : .isButton)
    }

    private func tint(for preset: ManualPreset) -> Color {
        switch preset {
        case .quiet: Theme.HUD.cool
        case .balanced: Theme.HUD.green
        case .performance: Theme.HUD.warm
        case .full: Theme.HUD.hot
        }
    }
}
