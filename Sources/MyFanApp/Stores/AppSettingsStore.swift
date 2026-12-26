import Foundation
import MyFanCore

@MainActor
final class AppSettingsStore: ObservableObject {
    private enum Key {
        static let temperatureUnit = "temperatureUnit"
        static let controlMode = "controlMode"
        static let manualPercent = "manualPercent"
        static let curvePoints = "curvePoints"
        static let restoreAutomaticOnQuit = "restoreAutomaticOnQuit"
        static let dangerousRangesUnlocked = "dangerousRangesUnlocked"
        static let normalUpperCelsius = "normalUpperCelsius"
        static let hotLowerCelsius = "hotLowerCelsius"
        static let normalColorHex = "normalColorHex"
        static let mediumColorHex = "mediumColorHex"
        static let hotColorHex = "hotColorHex"
        static let animateFanIcon = "animateFanIcon"
        static let controlTickSeconds = "controlTickSeconds"
        static let showsCPUModule = "showsCPUModule"
        static let showsMemoryModule = "showsMemoryModule"
        static let showsNetworkModule = "showsNetworkModule"
        static let moduleSpacing = "menuBarModulesSpacing"
        static let cpuGraphWidth = "cpuModuleGraphWidth"
        static let memoryGraphWidth = "memoryModuleGraphWidth"
        static let cpuColorMode = "cpuModuleColorMode"
        static let memoryColorMode = "memoryModuleColorMode"
        static let networkColorMode = "networkModuleColorMode"
        static let fanColorStyle = "fanColorStyle"
        static let performanceMode = "performanceMode"
        static let cpuNormalUpperPercent = "cpuNormalUpperPercent"
        static let cpuHotLowerPercent = "cpuHotLowerPercent"
        static let cpuNormalColorHex = "cpuNormalColorHex"
        static let cpuMediumColorHex = "cpuMediumColorHex"
        static let cpuHotColorHex = "cpuHotColorHex"
        static let memoryNormalUpperPercent = "memoryNormalUpperPercent"
        static let memoryHotLowerPercent = "memoryHotLowerPercent"
        static let memoryNormalColorHex = "memoryNormalColorHex"
        static let memoryMediumColorHex = "memoryMediumColorHex"
        static let memoryHotColorHex = "memoryHotColorHex"
        static let networkUpColorHex = "networkUpColorHex"
        static let networkDownColorHex = "networkDownColorHex"

        static let allKeys: [String] = [
            temperatureUnit, controlMode, manualPercent, curvePoints,
            restoreAutomaticOnQuit, dangerousRangesUnlocked,
            normalUpperCelsius, hotLowerCelsius, normalColorHex, mediumColorHex, hotColorHex,
            animateFanIcon, controlTickSeconds,
            showsCPUModule, showsMemoryModule, showsNetworkModule,
            moduleSpacing, cpuGraphWidth, memoryGraphWidth,
            cpuColorMode, memoryColorMode, networkColorMode,
            fanColorStyle, performanceMode,
            cpuNormalUpperPercent, cpuHotLowerPercent,
            cpuNormalColorHex, cpuMediumColorHex, cpuHotColorHex,
            memoryNormalUpperPercent, memoryHotLowerPercent,
            memoryNormalColorHex, memoryMediumColorHex, memoryHotColorHex,
            networkUpColorHex, networkDownColorHex,
        ]
    }

    /// 所有由本存储持久化的 UserDefaults 键（单一来源，供首次欢迎页识别老用户复用）。
    nonisolated static let allPersistedKeys: [String] =
        Key.allKeys + OverheatKey.allKeys + BatteryKey.allKeys + ModuleDisplayKey.allKeys

    static let controlTickRange: ClosedRange<Double> = 0.5...10

    private let defaults: UserDefaults

    @Published var temperatureUnit: TemperatureUnit {
        didSet { defaults.set(temperatureUnit.rawValue, forKey: Key.temperatureUnit) }
    }

    @Published var controlMode: FanControlMode {
        didSet { defaults.set(controlMode.rawValue, forKey: Key.controlMode) }
    }

    @Published var manualPercent: Double {
        didSet { defaults.set(manualPercent, forKey: Key.manualPercent) }
    }

    @Published var curvePoints: [CurvePoint] {
        didSet {
            curve = Self.buildCurve(from: curvePoints)
            saveCurvePoints()
        }
    }
    /// 缓存解析好的曲线，避免曲线模式每秒多次重建与排序。
    private(set) var curve: FanCurve?

    @Published var restoreAutomaticOnQuit: Bool {
        didSet { defaults.set(restoreAutomaticOnQuit, forKey: Key.restoreAutomaticOnQuit) }
    }

    @Published var dangerousRangesUnlocked: Bool {
        didSet { defaults.set(dangerousRangesUnlocked, forKey: Key.dangerousRangesUnlocked) }
    }

    @Published var normalUpperCelsius: Double {
        didSet { defaults.set(normalUpperCelsius, forKey: Key.normalUpperCelsius) }
    }

    @Published var hotLowerCelsius: Double {
        didSet { defaults.set(hotLowerCelsius, forKey: Key.hotLowerCelsius) }
    }

    @Published var normalColorHex: String {
        didSet { defaults.set(normalColorHex, forKey: Key.normalColorHex) }
    }

    @Published var mediumColorHex: String {
        didSet { defaults.set(mediumColorHex, forKey: Key.mediumColorHex) }
    }

    @Published var hotColorHex: String {
        didSet { defaults.set(hotColorHex, forKey: Key.hotColorHex) }
    }

    @Published var animateFanIcon: Bool {
        didSet { defaults.set(animateFanIcon, forKey: Key.animateFanIcon) }
    }

    @Published var controlTickSeconds: Double {
        didSet {
            let clamped = Self.clampedControlTick(controlTickSeconds)
            guard clamped == controlTickSeconds else {
                controlTickSeconds = clamped
                return
            }
            defaults.set(clamped, forKey: Key.controlTickSeconds)
        }
    }

    @Published var showsCPUModule: Bool {
        didSet { defaults.set(showsCPUModule, forKey: Key.showsCPUModule) }
    }

    @Published var showsMemoryModule: Bool {
        didSet { defaults.set(showsMemoryModule, forKey: Key.showsMemoryModule) }
    }

    @Published var showsNetworkModule: Bool {
        didSet { defaults.set(showsNetworkModule, forKey: Key.showsNetworkModule) }
    }

    @Published var moduleSpacing: ModuleSpacingLevel {
        didSet { defaults.set(moduleSpacing.rawValue, forKey: Key.moduleSpacing) }
    }

    @Published var cpuGraphWidth: ModuleGraphWidth {
        didSet { defaults.set(cpuGraphWidth.rawValue, forKey: Key.cpuGraphWidth) }
    }

    @Published var memoryGraphWidth: ModuleGraphWidth {
        didSet { defaults.set(memoryGraphWidth.rawValue, forKey: Key.memoryGraphWidth) }
    }

    @Published var cpuColorMode: ModuleColorMode {
        didSet { defaults.set(cpuColorMode.rawValue, forKey: Key.cpuColorMode) }
    }

    @Published var memoryColorMode: ModuleColorMode {
        didSet { defaults.set(memoryColorMode.rawValue, forKey: Key.memoryColorMode) }
    }

    @Published var networkColorMode: ModuleColorMode {
        didSet { defaults.set(networkColorMode.rawValue, forKey: Key.networkColorMode) }
    }

    @Published var fanColorStyle: FanColorStyle {
        didSet { defaults.set(fanColorStyle.rawValue, forKey: Key.fanColorStyle) }
    }

    @Published var performanceMode: PerformanceMode {
        didSet { defaults.set(performanceMode.rawValue, forKey: Key.performanceMode) }
    }

    // Per-module "By load" bands: user-editable percent thresholds and colors
    // for the CPU and RAM charts, plus the network arrow tints.

    @Published var cpuNormalUpperPercent: Double {
        didSet { defaults.set(cpuNormalUpperPercent, forKey: Key.cpuNormalUpperPercent) }
    }

    @Published var cpuHotLowerPercent: Double {
        didSet { defaults.set(cpuHotLowerPercent, forKey: Key.cpuHotLowerPercent) }
    }

    @Published var cpuNormalColorHex: String {
        didSet { defaults.set(cpuNormalColorHex, forKey: Key.cpuNormalColorHex) }
    }

    @Published var cpuMediumColorHex: String {
        didSet { defaults.set(cpuMediumColorHex, forKey: Key.cpuMediumColorHex) }
    }

    @Published var cpuHotColorHex: String {
        didSet { defaults.set(cpuHotColorHex, forKey: Key.cpuHotColorHex) }
    }

    @Published var memoryNormalUpperPercent: Double {
        didSet { defaults.set(memoryNormalUpperPercent, forKey: Key.memoryNormalUpperPercent) }
    }

    @Published var memoryHotLowerPercent: Double {
        didSet { defaults.set(memoryHotLowerPercent, forKey: Key.memoryHotLowerPercent) }
    }

    @Published var memoryNormalColorHex: String {
        didSet { defaults.set(memoryNormalColorHex, forKey: Key.memoryNormalColorHex) }
    }

    @Published var memoryMediumColorHex: String {
        didSet { defaults.set(memoryMediumColorHex, forKey: Key.memoryMediumColorHex) }
    }

    @Published var memoryHotColorHex: String {
        didSet { defaults.set(memoryHotColorHex, forKey: Key.memoryHotColorHex) }
    }

    @Published var networkUpColorHex: String {
        didSet { defaults.set(networkUpColorHex, forKey: Key.networkUpColorHex) }
    }

    @Published var networkDownColorHex: String {
        didSet { defaults.set(networkDownColorHex, forKey: Key.networkDownColorHex) }
    }

    init(defaults: UserDefaults = .standard) {
        self.defaults = defaults

        temperatureUnit = TemperatureUnit(rawValue: defaults.string(forKey: Key.temperatureUnit) ?? "") ?? .celsius
        controlMode = FanControlMode(rawValue: defaults.string(forKey: Key.controlMode) ?? "") ?? .manual

        let storedPercent = defaults.object(forKey: Key.manualPercent) as? Double
        manualPercent = storedPercent ?? 45

        let loadedCurvePoints = Self.loadCurvePoints(defaults: defaults)
        curvePoints = loadedCurvePoints
        curve = Self.buildCurve(from: loadedCurvePoints)

        if defaults.object(forKey: Key.restoreAutomaticOnQuit) == nil {
            restoreAutomaticOnQuit = true
        } else {
            restoreAutomaticOnQuit = defaults.bool(forKey: Key.restoreAutomaticOnQuit)
        }

        dangerousRangesUnlocked = defaults.bool(forKey: Key.dangerousRangesUnlocked)

        normalUpperCelsius = defaults.object(forKey: Key.normalUpperCelsius) as? Double ?? 45
        hotLowerCelsius = defaults.object(forKey: Key.hotLowerCelsius) as? Double ?? 70
        normalColorHex = defaults.string(forKey: Key.normalColorHex) ?? "#FFFFFF"
        mediumColorHex = defaults.string(forKey: Key.mediumColorHex) ?? "#FF9500"
        hotColorHex = defaults.string(forKey: Key.hotColorHex) ?? "#FF453A"

        if defaults.object(forKey: Key.animateFanIcon) == nil {
            animateFanIcon = true
        } else {
            animateFanIcon = defaults.bool(forKey: Key.animateFanIcon)
        }

        let storedTick = defaults.object(forKey: Key.controlTickSeconds) as? Double
        controlTickSeconds = Self.clampedControlTick(storedTick ?? 1)

        showsCPUModule = defaults.bool(forKey: Key.showsCPUModule)
        showsMemoryModule = defaults.bool(forKey: Key.showsMemoryModule)
        showsNetworkModule = defaults.bool(forKey: Key.showsNetworkModule)

        moduleSpacing = ModuleSpacingLevel(rawValue: defaults.string(forKey: Key.moduleSpacing) ?? "") ?? .together
        cpuGraphWidth = ModuleGraphWidth(rawValue: defaults.string(forKey: Key.cpuGraphWidth) ?? "") ?? .medium
        memoryGraphWidth = ModuleGraphWidth(rawValue: defaults.string(forKey: Key.memoryGraphWidth) ?? "") ?? .medium
        cpuColorMode = ModuleColorMode(rawValue: defaults.string(forKey: Key.cpuColorMode) ?? "") ?? .multicolor
        memoryColorMode = ModuleColorMode(rawValue: defaults.string(forKey: Key.memoryColorMode) ?? "") ?? .multicolor
        networkColorMode = ModuleColorMode(rawValue: defaults.string(forKey: Key.networkColorMode) ?? "") ?? .multicolor
        fanColorStyle = FanColorStyle(rawValue: defaults.string(forKey: Key.fanColorStyle) ?? "") ?? .temperature
        performanceMode = PerformanceMode(rawValue: defaults.string(forKey: Key.performanceMode) ?? "") ?? .efficient

        cpuNormalUpperPercent = defaults.object(forKey: Key.cpuNormalUpperPercent) as? Double ?? 60
        cpuHotLowerPercent = defaults.object(forKey: Key.cpuHotLowerPercent) as? Double ?? 85
        cpuNormalColorHex = defaults.string(forKey: Key.cpuNormalColorHex) ?? "#FFFFFF"
        cpuMediumColorHex = defaults.string(forKey: Key.cpuMediumColorHex) ?? "#FF9500"
        cpuHotColorHex = defaults.string(forKey: Key.cpuHotColorHex) ?? "#FF453A"
        memoryNormalUpperPercent = defaults.object(forKey: Key.memoryNormalUpperPercent) as? Double ?? 70
        memoryHotLowerPercent = defaults.object(forKey: Key.memoryHotLowerPercent) as? Double ?? 90
        memoryNormalColorHex = defaults.string(forKey: Key.memoryNormalColorHex) ?? "#FFFFFF"
        memoryMediumColorHex = defaults.string(forKey: Key.memoryMediumColorHex) ?? "#FF9500"
        memoryHotColorHex = defaults.string(forKey: Key.memoryHotColorHex) ?? "#FF453A"
        networkUpColorHex = defaults.string(forKey: Key.networkUpColorHex) ?? "#FF9500"
        networkDownColorHex = defaults.string(forKey: Key.networkDownColorHex) ?? "#0A84FF"
        loadOverheatSettings()
        loadBatterySettings()
        loadModuleDisplaySettings()
    }

    var enabledModules: [SystemModuleKind] {
        var modules: [SystemModuleKind] = []
        if showsNetworkModule { modules.append(.network) }
        if showsCPUModule { modules.append(.cpu) }
        if showsMemoryModule { modules.append(.memory) }
        if showsBatteryModule, BatteryMonitor.hasBattery { modules.append(.battery) }
        return modules
    }

    private static func buildCurve(from points: [CurvePoint]) -> FanCurve? {
        try? FanCurve(points: points.map { ($0.temperatureCelsius, $0.percent) })
    }

    var visualRules: TemperatureVisualRules {
        TemperatureVisualRules(normalUpperCelsius: normalUpperCelsius, hotLowerCelsius: hotLowerCelsius)
    }

    func addCurvePoint() {
        let sorted = curvePoints.sorted { $0.temperatureCelsius < $1.temperatureCelsius }
        let insertion = CurveEditRules.insertionPoint(
            sortedPoints: sorted.map { (temperature: $0.temperatureCelsius, percent: $0.percent) },
            temperatureRange: CurvePoint.temperatureRange
        )
        let newPoint = CurvePoint(temperatureCelsius: insertion.temperature, percent: insertion.percent)
        curvePoints = Self.normalizedCurvePoints(sorted + [newPoint])
    }

    func addCurvePoint(temperatureCelsius: Double, percent: Double) {
        let range = CurvePoint.temperatureRange
        let point = CurvePoint(
            temperatureCelsius: min(max(temperatureCelsius, range.lowerBound), range.upperBound).rounded(),
            percent: min(max(percent, 0), 100).rounded()
        )
        curvePoints = Self.normalizedCurvePoints(curvePoints + [point])
    }

    func removeCurvePoints(at offsets: IndexSet) {
        guard curvePoints.count - offsets.count >= 2 else { return }
        curvePoints.remove(atOffsets: offsets)
    }

    func removeCurvePoint(id: UUID) {
        guard curvePoints.count > 2 else { return }
        curvePoints.removeAll { $0.id == id }
    }

    func updateCurvePoint(_ point: CurvePoint) {
        guard let index = curvePoints.firstIndex(where: { $0.id == point.id }) else { return }
        var next = curvePoints
        next[index] = point
        curvePoints = Self.normalizedCurvePoints(next)
    }

    func resetCurveDefaults() {
        curvePoints = Self.defaultCurvePoints
    }

    func saveCurvePoints() {
        guard let data = try? JSONEncoder().encode(curvePoints) else { return }
        defaults.set(data, forKey: Key.curvePoints)
    }

    private static func loadCurvePoints(defaults: UserDefaults) -> [CurvePoint] {
        guard let data = defaults.data(forKey: Key.curvePoints),
            let decoded = try? JSONDecoder().decode([CurvePoint].self, from: data),
            decoded.count >= 2
        else {
            return defaultCurvePoints
        }
        return normalizedCurvePoints(decoded)
    }

    private static var defaultCurvePoints: [CurvePoint] {
        [
            // 适配核心温度口径：70°C 以上逐步加速，90°C 到默认安全上限。
            CurvePoint(temperatureCelsius: 50, percent: 30),
            CurvePoint(temperatureCelsius: 60, percent: 40),
            CurvePoint(temperatureCelsius: 70, percent: 55),
            CurvePoint(temperatureCelsius: 80, percent: 75),
            CurvePoint(temperatureCelsius: 90, percent: 90),
        ]
    }

    private static func clampedControlTick(_ seconds: Double) -> Double {
        guard seconds.isFinite else { return 1 }
        return min(max(seconds, controlTickRange.lowerBound), controlTickRange.upperBound)
    }

    private static func normalizedCurvePoints(_ points: [CurvePoint]) -> [CurvePoint] {
        guard !points.isEmpty else { return points }
        let sorted = points.sorted { lhs, rhs in
            if lhs.temperatureCelsius == rhs.temperatureCelsius {
                return lhs.id.uuidString < rhs.id.uuidString
            }
            return lhs.temperatureCelsius < rhs.temperatureCelsius
        }
        let normalized = CurveEditRules.normalized(
            sorted.map { (temperature: $0.temperatureCelsius, percent: $0.percent) },
            temperatureRange: CurvePoint.temperatureRange
        )
        return zip(sorted, normalized).map { point, values in
            CurvePoint(id: point.id, temperatureCelsius: values.temperature, percent: values.percent)
        }
    }

    // MARK: - 过热提醒
    // 独立区块：键、属性和读取都放在这里，不和上面的已有设置混在一起。

    private enum OverheatKey {
        static let enabled = "overheatAlertsEnabled"
        static let thresholdCelsius = "overheatThresholdCelsius"
        static let sustainSeconds = "overheatSustainSeconds"

        static let allKeys: [String] = [enabled, thresholdCelsius, sustainSeconds]
    }

    @Published var overheatAlertsEnabled = true {
        didSet { defaults.set(overheatAlertsEnabled, forKey: OverheatKey.enabled) }
    }

    /// 始终以摄氏度保存；界面按用户的温度单位显示。
    @Published var overheatThresholdCelsius = OverheatPolicy.defaultThresholdCelsius {
        didSet {
            let clamped = Self.clamped(overheatThresholdCelsius, to: OverheatPolicy.thresholdRange)
            guard clamped == overheatThresholdCelsius else {
                overheatThresholdCelsius = clamped
                return
            }
            defaults.set(clamped, forKey: OverheatKey.thresholdCelsius)
        }
    }

    @Published var overheatSustainSeconds = OverheatPolicy.defaultSustainSeconds {
        didSet {
            let clamped = Self.clamped(overheatSustainSeconds, to: OverheatPolicy.sustainRange)
            guard clamped == overheatSustainSeconds else {
                overheatSustainSeconds = clamped
                return
            }
            defaults.set(clamped, forKey: OverheatKey.sustainSeconds)
        }
    }

    var overheatPolicy: OverheatPolicy {
        OverheatPolicy(thresholdCelsius: overheatThresholdCelsius, sustainSeconds: overheatSustainSeconds)
    }

    private func loadOverheatSettings() {
        if defaults.object(forKey: OverheatKey.enabled) != nil {
            overheatAlertsEnabled = defaults.bool(forKey: OverheatKey.enabled)
        }
        if let threshold = defaults.object(forKey: OverheatKey.thresholdCelsius) as? Double {
            overheatThresholdCelsius = threshold
        }
        if let sustain = defaults.object(forKey: OverheatKey.sustainSeconds) as? Double {
            overheatSustainSeconds = sustain
        }
    }

    private static func clamped(_ value: Double, to range: ClosedRange<Double>) -> Double {
        guard value.isFinite else { return range.lowerBound }
        return min(max(value, range.lowerBound), range.upperBound)
    }

    // MARK: - 电池模块
    // 独立区块：键、属性和读取都放在这里，不和上面的已有设置混在一起。

    private enum BatteryKey {
        static let showsModule = "showsBatteryModule"
        static let colorMode = "batteryModuleColorMode"

        static let allKeys: [String] = [showsModule, colorMode]
    }

    /// 默认关闭；台式 Mac 即使打开也不会出现在菜单栏（见 enabledModules）。
    @Published var showsBatteryModule = false {
        didSet { defaults.set(showsBatteryModule, forKey: BatteryKey.showsModule) }
    }

    @Published var batteryColorMode = BatteryColorMode.level {
        didSet { defaults.set(batteryColorMode.rawValue, forKey: BatteryKey.colorMode) }
    }

    private func loadBatterySettings() {
        showsBatteryModule = defaults.bool(forKey: BatteryKey.showsModule)
        if let mode = BatteryColorMode(rawValue: defaults.string(forKey: BatteryKey.colorMode) ?? "") {
            batteryColorMode = mode
        }
    }

    // MARK: - 菜单栏模块显示样式
    // 独立区块：开多个模块时用精简样式缩短菜单栏。

    private enum ModuleDisplayKey {
        static let style = "menuBarModulesDisplayStyle"

        static let allKeys: [String] = [style]
    }

    /// 默认“自动”：开 3 个及以上模块时精简，新老用户开多个模块都不会太长。
    @Published var moduleDisplayStyle = ModuleDisplayStyle.auto {
        didSet { defaults.set(moduleDisplayStyle.rawValue, forKey: ModuleDisplayKey.style) }
    }

    /// 当前是否按精简样式绘制菜单栏模块（已结合开启的模块数）。
    var usesCompactModules: Bool {
        moduleDisplayStyle.usesCompactLayout(enabledModuleCount: enabledModules.count)
    }

    private func loadModuleDisplaySettings() {
        if let style = ModuleDisplayStyle(rawValue: defaults.string(forKey: ModuleDisplayKey.style) ?? "") {
            moduleDisplayStyle = style
        }
    }
}
