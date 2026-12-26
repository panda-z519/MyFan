import AppKit
import MyFanCore
import SwiftUI

/// Resolves each module's color style into concrete tints. Shared by the menu
/// bar labels and the detail popovers so the chart the user opens always
/// matches the one in the menu bar.
@MainActor
enum ModuleColorResolver {
    static func cpuChartColor(
        percent: Double?,
        settings: AppSettingsStore,
        adaptsToWindowBackground: Bool = false
    ) -> Color {
        percentChartColor(
            adaptsToWindowBackground: adaptsToWindowBackground,
            mode: settings.cpuColorMode,
            multicolor: multicolor(for: .cpu, adaptsToWindowBackground: adaptsToWindowBackground),
            band: SystemLoadRules.loadBand(
                forPercent: percent,
                normalUpperPercent: settings.cpuNormalUpperPercent,
                hotLowerPercent: settings.cpuHotLowerPercent
            ),
            normalHex: settings.cpuNormalColorHex,
            mediumHex: settings.cpuMediumColorHex,
            hotHex: settings.cpuHotColorHex
        )
    }

    static func memoryChartColor(
        percent: Double?,
        settings: AppSettingsStore,
        adaptsToWindowBackground: Bool = false
    ) -> Color {
        percentChartColor(
            adaptsToWindowBackground: adaptsToWindowBackground,
            mode: settings.memoryColorMode,
            multicolor: multicolor(for: .memory, adaptsToWindowBackground: adaptsToWindowBackground),
            band: SystemLoadRules.loadBand(
                forPercent: percent,
                normalUpperPercent: settings.memoryNormalUpperPercent,
                hotLowerPercent: settings.memoryHotLowerPercent
            ),
            normalHex: settings.memoryNormalColorHex,
            mediumHex: settings.memoryMediumColorHex,
            hotHex: settings.memoryHotColorHex
        )
    }

    /// Rates have no load semantics, so anything but multicolor/gray goes
    /// neutral; multicolor uses the user's own up/down tints.
    static func networkArrowTints(
        settings: AppSettingsStore,
        mode: ModuleColorMode? = nil,
        adaptsToWindowBackground: Bool = false
    ) -> (up: Color, down: Color) {
        switch mode ?? settings.networkColorMode {
        case .multicolor:
            return (
                tint(hexString: settings.networkUpColorHex, adaptsToWindowBackground: adaptsToWindowBackground),
                tint(hexString: settings.networkDownColorHex, adaptsToWindowBackground: adaptsToWindowBackground)
            )
        case .mono, .load:
            return (.primary, .primary)
        case .gray:
            let gray = gray(adaptsToWindowBackground: adaptsToWindowBackground)
            return (gray, gray)
        }
    }

    static func previewStyle(
        for mode: ModuleColorMode,
        metric: PercentModuleMetric,
        settings: AppSettingsStore
    ) -> AnyShapeStyle {
        switch mode {
        case .multicolor:
            return AnyShapeStyle(multicolor(for: metric, adaptsToWindowBackground: false))
        case .mono:
            return AnyShapeStyle(Color.primary)
        case .gray:
            return AnyShapeStyle(gray(adaptsToWindowBackground: false))
        case .load:
            let hexes =
                metric == .cpu
                ? [settings.cpuNormalColorHex, settings.cpuMediumColorHex, settings.cpuHotColorHex]
                : [settings.memoryNormalColorHex, settings.memoryMediumColorHex, settings.memoryHotColorHex]
            return AnyShapeStyle(
                LinearGradient(
                    colors: hexes.map { menuBarTint(hexString: $0) },
                    startPoint: .leading,
                    endPoint: .trailing
                )
            )
        }
    }

    static func menuBarTint(hexString: String) -> Color {
        tint(hexString: hexString, adaptsToWindowBackground: false)
    }

    // MARK: - 纯 AppKit 菜单栏 NSColor（零 SwiftUI 桥接，按外观缓存）

    static func menuBarGlyphColor(isDarkBar: Bool) -> NSColor {
        isDarkBar ? .white : .black
    }

    static func menuBarGrayColor(isDarkBar: Bool) -> NSColor {
        isDarkBar ? darkMenuBarGray : lightMenuBarGray
    }

    static func menuBarChartPlateColor(isDarkBar: Bool) -> NSColor {
        isDarkBar ? darkChartPlate : lightChartPlate
    }

    static func menuBarPercentNSColor(
        metric: PercentModuleMetric,
        percent: Double?,
        settings: AppSettingsStore,
        isDarkBar: Bool
    ) -> NSColor {
        let mode = metric == .cpu ? settings.cpuColorMode : settings.memoryColorMode
        switch mode {
        case .multicolor:
            switch metric {
            case .cpu:
                return isDarkBar ? darkMenuBarTeal : lightMenuBarTeal
            case .memory:
                return isDarkBar ? darkMenuBarIndigo : lightMenuBarIndigo
            }
        case .mono:
            return menuBarGlyphColor(isDarkBar: isDarkBar)
        case .gray:
            return menuBarGrayColor(isDarkBar: isDarkBar)
        case .load:
            let band: LoadBand
            let hex: String
            if metric == .cpu {
                band = SystemLoadRules.loadBand(
                    forPercent: percent,
                    normalUpperPercent: settings.cpuNormalUpperPercent,
                    hotLowerPercent: settings.cpuHotLowerPercent
                )
                switch band {
                case .normal: hex = settings.cpuNormalColorHex
                case .elevated: hex = settings.cpuMediumColorHex
                case .high: hex = settings.cpuHotColorHex
                }
            } else {
                band = SystemLoadRules.loadBand(
                    forPercent: percent,
                    normalUpperPercent: settings.memoryNormalUpperPercent,
                    hotLowerPercent: settings.memoryHotLowerPercent
                )
                switch band {
                case .normal: hex = settings.memoryNormalColorHex
                case .elevated: hex = settings.memoryMediumColorHex
                case .high: hex = settings.memoryHotColorHex
                }
            }
            return menuBarTintNSColor(hexString: hex, isDarkBar: isDarkBar)
        }
    }

    static func menuBarNetworkArrowNSColors(
        settings: AppSettingsStore,
        isDarkBar: Bool
    ) -> (up: NSColor, down: NSColor) {
        switch settings.networkColorMode {
        case .multicolor:
            return (
                menuBarTintNSColor(hexString: settings.networkUpColorHex, isDarkBar: isDarkBar),
                menuBarTintNSColor(hexString: settings.networkDownColorHex, isDarkBar: isDarkBar)
            )
        case .mono, .load:
            let glyph = menuBarGlyphColor(isDarkBar: isDarkBar)
            return (glyph, glyph)
        case .gray:
            let gray = menuBarGrayColor(isDarkBar: isDarkBar)
            return (gray, gray)
        }
    }

    static func menuBarTintNSColor(hexString: String, isDarkBar: Bool) -> NSColor {
        let key = (isDarkBar ? "d:" : "l:") + hexString
        if let cached = adaptedMenuBarNSColors[key] {
            return cached
        }
        let resolved: NSColor
        if let base = NSColor(hexString: hexString) {
            resolved = AppearancePalette.menuBarVariant(of: base, isDark: isDarkBar)
        } else {
            resolved = menuBarGlyphColor(isDarkBar: isDarkBar)
        }
        if adaptedMenuBarNSColors.count >= adaptedMenuBarNSColorLimit {
            adaptedMenuBarNSColors.removeAll(keepingCapacity: true)
        }
        adaptedMenuBarNSColors[key] = resolved
        return resolved
    }

    private static func multicolor(
        for metric: PercentModuleMetric,
        adaptsToWindowBackground: Bool
    ) -> Color {
        switch metric {
        case .cpu:
            return adaptsToWindowBackground ? Theme.accent : Theme.menuBarAccent
        case .memory:
            return adaptsToWindowBackground ? adaptedIndigo : menuBarIndigo
        }
    }

    private static func percentChartColor(
        adaptsToWindowBackground: Bool,
        mode: ModuleColorMode,
        multicolor: Color,
        band: LoadBand,
        normalHex: String,
        mediumHex: String,
        hotHex: String
    ) -> Color {
        switch mode {
        case .multicolor:
            return multicolor
        case .mono:
            return .primary
        case .gray:
            return gray(adaptsToWindowBackground: adaptsToWindowBackground)
        case .load:
            switch band {
            case .normal:
                return tint(hexString: normalHex, adaptsToWindowBackground: adaptsToWindowBackground)
            case .elevated:
                return tint(hexString: mediumHex, adaptsToWindowBackground: adaptsToWindowBackground)
            case .high:
                return tint(hexString: hotHex, adaptsToWindowBackground: adaptsToWindowBackground)
            }
        }
    }

    private static let adaptedIndigo = AppearancePalette.lightAdapted(.indigo)
    private static let menuBarIndigo = AppearancePalette.menuBarAdapted(.systemIndigo)
    private static let darkMenuBarTeal = resolveSystemMenuBarColor(.systemTeal, isDarkBar: true)
    private static let lightMenuBarTeal = resolveSystemMenuBarColor(.systemTeal, isDarkBar: false)
    private static let darkMenuBarIndigo = resolveSystemMenuBarColor(.systemIndigo, isDarkBar: true)
    private static let lightMenuBarIndigo = resolveSystemMenuBarColor(.systemIndigo, isDarkBar: false)
    private static let darkMenuBarGray = NSColor.white.withAlphaComponent(0.55)
    private static let lightMenuBarGray = NSColor.black.withAlphaComponent(0.55)
    private static let darkChartPlate = NSColor.black.withAlphaComponent(0.3)
    private static let lightChartPlate = NSColor.black.withAlphaComponent(0.1)
    private static let adaptedTintLimit = 64
    private static var adaptedTints: [String: Color] = [:]
    private static let adaptedMenuBarNSColorLimit = 128
    private static var adaptedMenuBarNSColors: [String: NSColor] = [:]

    private static func resolveSystemMenuBarColor(_ color: NSColor, isDarkBar: Bool) -> NSColor {
        let appearance = NSAppearance(named: isDarkBar ? .darkAqua : .aqua)
        var resolved = color
        appearance?.performAsCurrentDrawingAppearance {
            resolved = AppearancePalette.menuBarVariant(of: color, isDark: isDarkBar)
        }
        return resolved
    }

    /// Hierarchical `.secondary` loses its vibrancy blend inside a status item
    /// and renders as a muddy gray on the wallpaper; a plain alpha does not.
    private static func gray(adaptsToWindowBackground: Bool) -> Color {
        adaptsToWindowBackground ? .secondary : Color.primary.opacity(0.55)
    }

    /// A fresh dynamic color per tick would re-arm the tint animations.
    private static func tint(hexString: String, adaptsToWindowBackground: Bool) -> Color {
        let key = (adaptsToWindowBackground ? "window:" : "menubar:") + hexString
        if let cached = adaptedTints[key] {
            return cached
        }
        let base = NSColor(hexString: hexString) ?? .labelColor
        let adapted =
            adaptsToWindowBackground
            ? AppearancePalette.lightAdapted(Color(nsColor: base))
            : AppearancePalette.menuBarAdapted(base)
        if adaptedTints.count >= adaptedTintLimit {
            adaptedTints.removeAll(keepingCapacity: true)
        }
        adaptedTints[key] = adapted
        return adapted
    }
}
