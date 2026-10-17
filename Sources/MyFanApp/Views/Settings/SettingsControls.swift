import SwiftUI

struct ColorPresetPicker: View {
    @Binding var selection: String

    private var presets: [ColorPreset] {
        [
            ColorPreset(name: "color.white".localized, hex: "#FFFFFF"),
            ColorPreset(name: "color.green".localized, hex: "#30D158"),
            ColorPreset(name: "color.yellow".localized, hex: "#FFD60A"),
            ColorPreset(name: "color.orange".localized, hex: "#FF9500"),
            ColorPreset(name: "color.red".localized, hex: "#FF453A"),
            ColorPreset(name: "color.blue".localized, hex: "#0A84FF"),
        ]
    }

    var body: some View {
        HStack(spacing: 7) {
            ForEach(presets) { preset in
                Button {
                    selection = preset.hex
                } label: {
                    ZStack {
                        Circle()
                            .fill(Color(hexString: preset.hex))
                            .overlay(Circle().strokeBorder(fillBorderColor(for: preset), lineWidth: 1))
                            .shadow(color: .black.opacity(0.16), radius: 1, y: 1)
                            .padding(selectionMatches(preset) ? Theme.Layout.swatchRingInset : 0)

                        if selectionMatches(preset) {
                            Circle()
                                .strokeBorder(Theme.accent, lineWidth: Theme.Layout.swatchRingWidth)
                        }
                    }
                    .frame(width: Theme.Layout.swatchDiameter, height: Theme.Layout.swatchDiameter)
                    .contentShape(Circle())
                }
                .buttonStyle(.plain)
                .accessibilityLabel(preset.name)
                .accessibilityAddTraits(selectionMatches(preset) ? .isSelected : [])
            }
        }
    }

    private func selectionMatches(_ preset: ColorPreset) -> Bool {
        selection.uppercased() == preset.hex
    }

    private func fillBorderColor(for preset: ColorPreset) -> Color {
        preset.hex == "#FFFFFF" ? .secondary : .clear
    }
}

extension HelperCommandService.HelperState {
    var localizedTitle: String {
        switch self {
        case .ready:
            return "helper.state.authorized".localized
        case .needsApproval:
            return "helper.state.approval_needed".localized
        case .needsAuthorization:
            return "helper.state.not_authorized".localized
        case .unavailable:
            return "helper.state.unavailable".localized
        case .stale:
            return "helper.state.reload_needed".localized
        case .reloading:
            return "helper.state.reloading".localized
        case .failed:
            return "helper.state.failed".localized
        case .unknown:
            return "helper.state.checking".localized
        }
    }

    var tint: Color {
        switch self {
        case .ready:
            return .green
        case .needsApproval:
            return .yellow
        case .needsAuthorization, .unknown:
            return .secondary
        case .stale:
            return .orange
        case .reloading:
            return .blue
        case .unavailable, .failed:
            return .red
        }
    }

    var glyph: MyFanGlyph {
        switch self {
        case .ready:
            return .shieldCheck
        case .needsApproval:
            return .shieldWait
        case .needsAuthorization:
            return .safety
        case .stale, .reloading:
            return .sync
        case .unavailable, .failed:
            return .shieldAlert
        case .unknown:
            return .shield
        }
    }
}

private struct ColorPreset: Identifiable {
    let name: String
    let hex: String

    var id: String { hex }
}
