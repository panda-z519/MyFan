import SwiftUI

/// The network module card: simulated preview, color mode, and per-direction
/// arrow colors when multicolor is on.
struct NetworkModuleSection: View {
    @ObservedObject var settings: AppSettingsStore
    let simulator: ModulePreviewSimulator

    var body: some View {
        SettingsSurface(icon: .network, title: "settings.display.module_network".localized) {
            SimulatedPreviewCapsule {
                SimulatedNetworkModulePreview(simulator: simulator, settings: settings)
            }

            HiddenModuleHint(isShown: settings.showsNetworkModule)

            SettingsDivider()

            metricRows
        }
        .animation(Theme.Anim.smooth, value: settings.networkColorMode)
    }

    @ViewBuilder
    private var metricRows: some View {
        SettingsGroupHeader(
            title: "settings.display.modules.color".localized,
            caption: "settings.display.modules.color.caption.network".localized
        )

        OptionTilePicker(
            options: [ModuleColorMode.multicolor, .mono, .gray],
            selection: $settings.networkColorMode,
            label: \.localizedName
        ) { mode in
            let tints = ModuleColorResolver.networkArrowTints(settings: settings, mode: mode)
            NetworkModuleSegment(
                upload: 1_250_000,
                download: 86_000,
                upTint: tints.up,
                downTint: tints.down,
                animated: false
            )
        }

        if settings.networkColorMode == .multicolor {
            SettingsDivider()

            NetworkColorRow(
                title: "settings.display.network.upload_color".localized,
                symbol: .arrowUp,
                colorHex: settings.colorHexBinding(\.networkUpColorHex)
            )

            SettingsDivider()

            NetworkColorRow(
                title: "settings.display.network.download_color".localized,
                symbol: .arrowDown,
                colorHex: settings.colorHexBinding(\.networkDownColorHex)
            )
        }
    }
}

private struct NetworkColorRow: View {
    let title: String
    let symbol: MyFanGlyph
    @Binding var colorHex: String

    var body: some View {
        HStack(spacing: 12) {
            Label(title, glyph: symbol, size: 15)
                .font(.callout.weight(.semibold))

            Spacer()

            ColorPresetPicker(selection: $colorHex)
        }
        .padding(.vertical, 2)
    }
}

struct SimulatedNetworkModulePreview: View {
    @ObservedObject var simulator: ModulePreviewSimulator
    @ObservedObject var settings: AppSettingsStore

    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        let tints = ModuleColorResolver.networkArrowTints(settings: settings)
        NetworkModuleSegment(
            upload: simulator.uploadBytesPerSecond,
            download: simulator.downloadBytesPerSecond,
            upTint: tints.up,
            downTint: tints.down,
            animated: settings.performanceMode == .full && !reduceMotion,
            compact: settings.usesCompactModules
        )
        .frame(height: 22)
    }
}
