import CoreGraphics
import Foundation

/// 百分比类型的菜单栏模块（CPU 或内存），供配色解析与设置页预览共用。
enum PercentModuleMetric {
    case cpu
    case memory
}

/// System modules available in the menu bar, in their fixed left-to-right
/// order.
enum SystemModuleKind: String, CaseIterable, Identifiable {
    case network
    case cpu
    case memory
    case battery

    var id: String { rawValue }

    var localizedName: String {
        switch self {
        case .cpu:
            return "system.cpu".localized
        case .memory:
            return "system.memory".localized
        case .network:
            return "system.network".localized
        case .battery:
            return "system.battery".localized
        }
    }
}

/// Breathing room each module keeps around itself in the menu bar. At
/// Together the modules fuse into a single status item so even the system's
/// own gap between items disappears; the other levels keep independent items
/// and this padding is what separates them on top of that system gap.
enum ModuleSpacingLevel: String, CaseIterable, Identifiable {
    case together
    case tight
    case regular
    case roomy

    static let fusedModuleGap: CGFloat = 6
    static let statusItemSpacing = 8

    var id: String { rawValue }

    var padding: CGFloat {
        switch self {
        case .together, .tight:
            return 0
        case .regular:
            return 2
        case .roomy:
            return 4
        }
    }

    var localizedName: String {
        "module.spacing.\(rawValue)".localized
    }
}

/// Length of the CPU/RAM sparkline charts in the menu bar.
enum ModuleGraphWidth: String, CaseIterable, Identifiable {
    case compact
    case medium
    case wide

    var id: String { rawValue }

    var width: CGFloat {
        switch self {
        case .compact:
            return 18
        case .medium:
            return 26
        case .wide:
            return 40
        }
    }

    var localizedName: String {
        "module.graph.\(rawValue)".localized
    }
}

/// How one module's chart or arrows are tinted.
enum ModuleColorMode: String, CaseIterable, Identifiable {
    /// The module keeps its own tint (teal CPU, indigo RAM, orange/blue net).
    case multicolor
    /// The menu bar's label color.
    case mono
    /// Charts and arrows in gray; values stay in the label color.
    case gray
    /// The chart takes the temperature-band colors as usage climbs.
    case load

    var id: String { rawValue }

    var localizedName: String {
        "module.color.\(rawValue)".localized
    }
}

/// How the fan icon and temperature text are tinted.
enum FanColorStyle: String, CaseIterable, Identifiable {
    /// The temperature-band colors (current behavior).
    case temperature
    /// The menu bar's label color.
    case mono
    /// Always gray.
    case gray

    var id: String { rawValue }

    var localizedName: String {
        switch self {
        case .temperature:
            return "module.color.temperature".localized
        case .mono:
            return "module.color.mono".localized
        case .gray:
            return "module.color.gray".localized
        }
    }
}

/// 电池模块的着色方式。
enum BatteryColorMode: String, CaseIterable, Identifiable {
    /// 按电量变色：低于 20% 玫红、20%–50% 琥珀、其余青色。
    case level
    /// 跟随菜单栏文字颜色。
    case mono
    /// 电池图形为灰色，数值保持菜单栏文字颜色。
    case gray

    var id: String { rawValue }

    var localizedName: String {
        switch self {
        case .level:
            return "module.color.battery_level".localized
        case .mono:
            return "module.color.mono".localized
        case .gray:
            return "module.color.gray".localized
        }
    }
}

/// 菜单栏模块的显示样式。精简样式每个模块只画两行小字（标题或小图标在上、
/// 数值在下），不带走势图，开多个模块时菜单栏明显更短。
enum ModuleDisplayStyle: String, CaseIterable, Identifiable {
    /// 开启的模块达到 `autoCompactThreshold` 个时自动改用精简样式。
    case auto
    /// 始终带走势图（原有样式）。
    case chart
    /// 始终精简。
    case compact

    static let autoCompactThreshold = 3
    /// 精简样式下“合并”模式里模块之间的间距（原为 6）。
    static let compactFusedGap: CGFloat = 4

    var id: String { rawValue }

    func usesCompactLayout(enabledModuleCount: Int) -> Bool {
        switch self {
        case .auto:
            return enabledModuleCount >= Self.autoCompactThreshold
        case .chart:
            return false
        case .compact:
            return true
        }
    }

    var localizedName: String {
        "module.display_style.\(rawValue)".localized
    }
}
