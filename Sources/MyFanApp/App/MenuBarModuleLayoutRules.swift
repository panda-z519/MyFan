import CoreGraphics

/// 合并状态项里一次点击落在哪里。
enum FusedClickTarget: Equatable {
    case fan
    case module(SystemModuleKind)
}

/// 菜单栏模块的排序与命中计算。风扇固定在最前（最左），模块依次排在它右侧，
/// 顺序同 `SystemModuleKind.allCases`：网络、CPU、内存、电池。纯函数，便于测试。
enum MenuBarModuleLayoutRules {
    /// 独立状态项的初始位置。macOS 的 "NSStatusItem Preferred Position" 从屏幕
    /// 右边缘量起，数值越大越靠左；每个模块比风扇小一档，依次往右排，网络最贴近风扇。
    static func seededPosition(fanPosition: Double, module: SystemModuleKind) -> Double {
        let order = SystemModuleKind.allCases.firstIndex(of: module) ?? 0
        return max(1, fanPosition - Double(order + 1))
    }

    /// `x` 是相对模块条（位于风扇右侧）的横坐标。落在风扇与模块条之间间距左半边
    /// 及更左的点击归风扇；其余点击取水平距离最近的模块，间隙里的点击归最近的邻居。
    static func clickTarget(
        atX x: CGFloat,
        fanGap: CGFloat,
        segmentFrames: [SystemModuleKind: CGRect],
        fallback: SystemModuleKind?
    ) -> FusedClickTarget? {
        guard x >= -fanGap / 2 else { return .fan }
        let nearest = segmentFrames.min { lhs, rhs in
            distance(from: x, to: lhs.value) < distance(from: x, to: rhs.value)
        }
        guard let module = nearest?.key ?? fallback else { return nil }
        return .module(module)
    }

    private static func distance(from x: CGFloat, to frame: CGRect) -> CGFloat {
        if x < frame.minX { return frame.minX - x }
        if x > frame.maxX { return x - frame.maxX }
        return 0
    }
}
