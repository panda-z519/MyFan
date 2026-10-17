import Foundation

/// 手动模式的快捷档位。每档是当前允许手动区间里的一个固定位置，所以
/// “全速”始终遵守“极限范围”安全锁：未解锁时就是允许的最高值。
/// 选中状态由当前手动百分比推导，不单独保存。
enum ManualPreset: String, CaseIterable, Identifiable {
    case quiet
    case balanced
    case performance
    case full

    var id: String { rawValue }

    /// 在手动区间里的相对位置（0 = 下限，1 = 上限）。
    var fraction: Double {
        switch self {
        case .quiet: 0
        case .balanced: 0.4
        case .performance: 0.7
        case .full: 1
        }
    }

    var label: String {
        "manual.preset.\(rawValue)".localized
    }

    var icon: MyFanGlyph {
        switch self {
        case .quiet: .quiet
        case .balanced: .balanced
        case .performance: .performance
        case .full: .full
        }
    }

    /// 档位的最低位置：解锁极限范围后下限可能是 0%，一键停转太危险，
    /// 0% 只允许用滑块显式设置。
    static let minimumPresetPercent: Double = 20

    func percent(in range: ClosedRange<Double>) -> Double {
        let floor = min(max(range.lowerBound, Self.minimumPresetPercent), range.upperBound)
        return (floor + fraction * (range.upperBound - floor)).rounded()
    }

    /// 当前百分比正好落在某一档上时返回该档，否则为 nil（用户拖过滑块）。
    static func matching(percent: Double, in range: ClosedRange<Double>) -> ManualPreset? {
        allCases.first { abs($0.percent(in: range) - percent.rounded()) < 0.5 }
    }
}
