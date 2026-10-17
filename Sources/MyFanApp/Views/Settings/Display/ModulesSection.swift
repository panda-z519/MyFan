import SwiftUI

struct ModulesSection: View {
    @ObservedObject var settings: AppSettingsStore
    let simulator: ModulePreviewSimulator
    let monitor: FanMonitor
    let isActive: Bool

    private struct ModuleToggle: Identifiable {
        let module: SystemModuleKind
        let titleKey: String
        let isOn: Binding<Bool>

        var id: SystemModuleKind { module }
    }

    private var moduleToggles: [ModuleToggle] {
        [
            ModuleToggle(module: .network, titleKey: "settings.display.module_network", isOn: $settings.showsNetworkModule),
            ModuleToggle(module: .cpu, titleKey: "settings.display.module_cpu", isOn: $settings.showsCPUModule),
            ModuleToggle(module: .memory, titleKey: "settings.display.module_memory", isOn: $settings.showsMemoryModule),
            ModuleToggle(module: .battery, titleKey: "settings.display.module_battery", isOn: $settings.showsBatteryModule),
        ]
    }

    var body: some View {
        SettingsSurface(icon: .modules, title: "settings.display.menubar_modules".localized) {
            SimulatedPreviewCapsule {
                HStack(
                    spacing: settings.moduleSpacing == .together
                        ? ModuleSpacingLevel.fusedModuleGap : SimulatedModulesBarPreview.separateItemGap
                ) {
                    // 与菜单栏一致：风扇在前，模块依次排在右侧。
                    FanMenuBarItemLivePreview(settings: settings, monitor: monitor, isActive: isActive)
                    SimulatedModulesBarPreview(simulator: simulator, settings: settings)
                }
            }

            SettingsDivider()

            SettingsGroupHeader(
                title: "settings.display.modules.visible".localized,
                caption: "settings.display.modules.visible.caption".localized
            )

            HStack(alignment: .top, spacing: 10) {
                ForEach(moduleToggles) { toggle in
                    // 台式 Mac 没有电池：电池卡片显示为不可用，点击无效。
                    let isAvailable = toggle.module != .battery || BatteryMonitor.hasBattery
                    let isOn = isAvailable && toggle.isOn.wrappedValue
                    OptionTile(
                        title: toggle.titleKey.localized,
                        caption: isAvailable ? nil : "settings.display.battery.unavailable.short".localized,
                        isSelected: isOn,
                        action: {
                            guard isAvailable else { return }
                            toggle.isOn.wrappedValue.toggle()
                        }
                    ) {
                        ModuleSample(module: toggle.module, settings: settings)
                            .opacity(isOn ? 1 : 0.35)
                    }
                    .disabled(!isAvailable)
                }
            }

            SettingsDivider()

            SettingsGroupHeader(
                title: "settings.display.modules.style".localized,
                caption: "settings.display.modules.style.caption".localized
            )

            HStack(alignment: .top, spacing: 10) {
                ForEach(ModuleDisplayStyle.allCases) { style in
                    OptionTile(
                        title: style.localizedName,
                        caption: "module.display_style.\(style.rawValue).caption".localized,
                        isSelected: settings.moduleDisplayStyle == style,
                        action: { settings.moduleDisplayStyle = style }
                    ) {
                        DisplayStyleSample(style: style)
                    }
                }
            }

            SettingsDivider()

            SettingsGroupHeader(
                title: "settings.display.modules.spacing".localized,
                caption: "settings.display.modules.spacing.caption".localized
            )

            OptionTilePicker(
                options: ModuleSpacingLevel.allCases,
                selection: $settings.moduleSpacing,
                label: \.localizedName
            ) { level in
                SpacingSample(level: level)
            }

            ReorderTip()
        }
        .animation(Theme.Anim.smooth, value: settings.enabledModules)
    }
}

private struct ModuleSample: View {
    let module: SystemModuleKind
    @ObservedObject var settings: AppSettingsStore

    var body: some View {
        switch module {
        case .cpu:
            SamplePercentModule(
                title: "system.cpu".localized,
                style: ModuleColorResolver.previewStyle(for: settings.cpuColorMode, metric: .cpu, settings: settings),
                graphWidth: settings.cpuGraphWidth.width
            )
        case .memory:
            SamplePercentModule(
                title: "system.memory".localized,
                style: ModuleColorResolver.previewStyle(for: settings.memoryColorMode, metric: .memory, settings: settings),
                graphWidth: settings.memoryGraphWidth.width
            )
        case .network:
            let tints = ModuleColorResolver.networkArrowTints(settings: settings)
            NetworkModuleSegment(
                upload: 1_250_000,
                download: 86_000,
                upTint: tints.up,
                downTint: tints.down,
                animated: false
            )
        case .battery:
            BatteryModuleSegment(percent: 76, isCharging: false, mode: settings.batteryColorMode)
        }
    }
}

private struct SpacingSample: View {
    let level: ModuleSpacingLevel

    var body: some View {
        HStack(spacing: gap) {
            MyFanIcon(.fan, size: 12)
                .foregroundStyle(Color.primary.opacity(0.75))
            ForEach(0..<3, id: \.self) { _ in
                RoundedRectangle(cornerRadius: 2.5, style: .continuous)
                    .fill(Color.primary.opacity(0.75))
                    .frame(width: 15, height: 9)
            }
        }
        .padding(level == .together ? 3 : 0)
        .background(
            RoundedRectangle(cornerRadius: 4, style: .continuous)
                .fill(Color.primary.opacity(level == .together ? 0.16 : 0))
        )
    }

    private var gap: CGFloat {
        switch level {
        case .together: return 3
        case .tight: return 6
        case .regular: return 7.5
        case .roomy: return 10
        }
    }
}

private struct ReorderTip: View {
    var body: some View {
        HStack(alignment: .firstTextBaseline, spacing: 8) {
            MyFanIcon(.command, size: 13)
                .foregroundStyle(Theme.accent)
                .alignmentGuide(.firstTextBaseline) { $0[.bottom] - 2 }
            Text("settings.display.modules.reorder_tip".localized)
                .font(.caption)
                .foregroundStyle(Theme.HUD.textSecondary)
                .fixedSize(horizontal: false, vertical: true)
            Spacer(minLength: 0)
        }
        .padding(.horizontal, 10)
        .padding(.vertical, 8)
        .background(
            RoundedRectangle(cornerRadius: 8, style: .continuous)
                .fill(Theme.accent.opacity(0.08))
        )
    }
}

/// All enabled modules side by side with the chosen spacing, approximating
/// how the menu bar lays them out (Together fuses them with small gaps).
struct SimulatedModulesBarPreview: View {
    static let separateItemGap = CGFloat(ModuleSpacingLevel.statusItemSpacing)

    @ObservedObject var simulator: ModulePreviewSimulator
    @ObservedObject var settings: AppSettingsStore

    var body: some View {
        let modules = settings.enabledModules
        if modules.isEmpty {
            Label("settings.display.modules.none_hint".localized, glyph: .hidden, size: 13)
                .font(.caption)
                .foregroundStyle(Theme.HUD.textSecondary)
                .padding(.vertical, 2)
        } else {
            HStack(spacing: moduleGap) {
                ForEach(modules) { module in
                    segment(for: module)
                        .padding(.horizontal, settings.moduleSpacing.padding)
                }
            }
            .frame(height: 22)
            .animation(Theme.Anim.smooth, value: settings.moduleSpacing)
        }
    }

    /// 与菜单栏一致：合并模式在精简样式下间距更窄。
    private var moduleGap: CGFloat {
        guard settings.moduleSpacing == .together else { return Self.separateItemGap }
        return settings.usesCompactModules ? ModuleDisplayStyle.compactFusedGap : ModuleSpacingLevel.fusedModuleGap
    }

    @ViewBuilder
    private func segment(for module: SystemModuleKind) -> some View {
        switch module {
        case .cpu:
            SimulatedPercentModulePreview(simulator: simulator, settings: settings, metric: .cpu)
        case .memory:
            SimulatedPercentModulePreview(simulator: simulator, settings: settings, metric: .memory)
        case .network:
            SimulatedNetworkModulePreview(simulator: simulator, settings: settings)
        case .battery:
            LiveBatteryModulePreview(settings: settings)
        }
    }
}

/// 显示样式选项卡里的示意：图表样式带走势图，精简样式两行小字。
private struct DisplayStyleSample: View {
    let style: ModuleDisplayStyle

    /// 填满图表容量，示意图才是一整段走势。
    /// 分步写并标明类型：较旧的编译器（Xcode 26）推断整条表达式会超时。
    private static let history: [Double] = (0..<SystemStatsMonitor.historyCapacity).map { (index: Int) -> Double in
        let position = Double(index)
        let wave: Double = 22 * sin(position / 6)
        return 38 + wave + position / 3
    }

    var body: some View {
        HStack(spacing: style == .chart ? 6 : 4) {
            segment(title: "system.cpu".localized, percent: 64)
            segment(title: "system.memory".localized, percent: 58)
        }
    }

    private func segment(title: String, percent: Double) -> some View {
        PercentModuleSegment(
            title: title,
            percent: percent,
            history: Self.history,
            color: Theme.menuBarAccent,
            graphWidth: ModuleGraphWidth.compact.width,
            tickSeconds: 1,
            animated: false,
            compact: style != .chart
        )
    }
}
