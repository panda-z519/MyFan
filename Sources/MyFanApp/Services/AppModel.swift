import AppKit
import Combine
import Foundation
import MyFanCore
import os

@MainActor
final class AppModel: ObservableObject {
    let settings: AppSettingsStore
    let monitor: FanMonitor
    let systemStats: SystemStatsMonitor
    let loginManager: LaunchAtLoginManager
    let helperService: HelperCommandService
    let overheatAlerts: OverheatAlertService

    @Published var isWriting = false
    @Published var isApplyingFanTarget = false
    @Published var lastActionMessage = "status.ready".localized
    @Published var isManualControlActive = false
    @Published private(set) var controlContested = false
    @Published private(set) var curveSuspended = false

    var presentSettings: ((SettingsTab) -> Void)?
    var presentFanControlGuide: (() -> Void)?

    private var fanApplyInFlight = false
    private let debounceWindow = DebounceWindow(delay: 0.55)
    private let targetRules = FanTargetRules()
    private var cancellables = Set<AnyCancellable>()
    private var manualApplyTask: Task<Void, Never>?
    /// 曲线模式下风扇在宽限期内尚未到位时，安排的一次性宽限期满后复检任务；
    /// 正常稳态下为 nil，零额外轮询唤醒。
    private var curveSyncTask: Task<Void, Never>?
    private var pendingFanTargetApplyPercent: Double?
    /// 风扇正在交还系统时用户又选了某个手动目标：不丢弃，交还完成后立即接管。
    private var manualIntentAfterRestore: Double?
    /// “系统”档两段式交还中，等待 5 秒后再完全交给 macOS 的任务。
    private var systemHandoffTask: Task<Void, Never>?
    static let systemHandoffDelaySeconds: Double = 5
    private var lastAppliedCurvePercent: Double?
    private var didRunLiveControl = false
    private var suppressManualApply = false
    private var pendingModeActivationAfterHelperReady = false
    private let contestedStreakLimit = 2
    /// 至少持续这么久仍不一致才亮横幅，避免 boostRefresh（0.25s）0.5 秒内误报。
    private let contestedConfirmSeconds: TimeInterval = 1.5
    private var contestedStreak = 0
    private var contestedSince: TimeInterval?
    /// 加速宽限期的基准：上一次明显变化的目标转速、变化时刻，以及转速
    /// 开始持续对不上的时刻（都用系统运行时间）。
    private var contestedTargetRPM: Double?
    private var contestedTargetChangedAt: TimeInterval = 0
    private var contestedMismatchSince: TimeInterval?
    private let log = Logger(subsystem: "io.github.pandaz519.MyFan", category: "app-model")

    init() {
        settings = AppSettingsStore()
        monitor = FanMonitor()
        systemStats = SystemStatsMonitor()
        loginManager = LaunchAtLoginManager()
        helperService = HelperCommandService()
        overheatAlerts = OverheatAlertService(settings: settings, monitor: monitor)
        bindManualSlider()
        bindControlMode()
        bindDangerousRanges()
        bindHelperReadiness()
        bindControlTick()
        bindCurveSnapshot()
        bindContestedState()
        bindSystemModules()
    }

    var manualTargetRPM: Double? {
        targetRPM(percent: manualDisplayPercent)
    }

    var actualRPM: Double? {
        monitor.snapshot.fan?.currentRPM
    }

    var fans: [FanInfo] {
        monitor.snapshot.fans
    }

    var manualDisplayPercent: Double {
        boundedManualPercent(settings.manualPercent)
    }

    var minimumFanPercent: Double {
        targetRules.minimumPercentFloor(
            fans: monitor.snapshot.fans,
            dangerousUnlocked: settings.dangerousRangesUnlocked
        )
    }

    var manualPercentRange: ClosedRange<Double> {
        targetRules.manualPercentRange(
            fans: monitor.snapshot.fans,
            dangerousUnlocked: settings.dangerousRangesUnlocked
        )
    }

    var curveTargetPercent: Double? {
        curveTargetPercent(for: monitor.snapshot.temperatureCelsius)
    }

    var effectiveCurveTargetPercent: Double? {
        guard let percent = curveTargetPercent else { return nil }
        return boundedManualPercent(percent)
    }

    var curveTargetRPM: Double? {
        guard let percent = effectiveCurveTargetPercent else { return nil }
        return targetRPM(percent: percent)
    }

    var helperReady: Bool {
        helperService.isReady
    }

    var helperStatusSummary: String {
        helperService.statusSummary
    }

    func start() {
        monitor.start(refreshIntervalSeconds: settings.controlTickSeconds)
        helperService.startMonitoring()
        log.info(
            "app started mode=\(self.settings.controlMode.rawValue, privacy: .public)"
        )
    }

    func authorizeHelper() {
        guard !isWriting else { return }
        isWriting = true
        lastActionMessage = "status.checking_helper".localized
        Task {
            var repaired = false
            do {
                try await helperService.userRepair()
                lastActionMessage = "status.helper_ready".localized
                log.info("helper repaired")
                repaired = true
            } catch {
                lastActionMessage = error.localizedDescription
                log.error("helper repair failed: \(error.localizedDescription, privacy: .public)")
            }
            // 先解除 isWriting 再激活当前模式，避免曲线模式被 !isWriting 拦下。
            isWriting = false
            if repaired {
                activateSelectedModeAfterHelperReady()
            }
        }
    }

    func refreshHelperState() {
        helperService.requestImmediateRefresh()
    }

    func showFanControlGuide() {
        presentFanControlGuide?()
    }

    func openLoginItemsSettings() {
        helperService.openLoginItemsSettings()
    }

    /// 档位或过热横幅一键接管：直接设定手动百分比并立即写入一次，
    /// 跳过滑块使用的延迟写入，避免同一个值走两次 XPC。
    func takeManualControl(at percent: Double) {
        log.info("user selected manual target percent=\(percent, privacy: .public) restoring=\(self.isWriting, privacy: .public)")
        systemHandoffTask?.cancel()
        systemHandoffTask = nil
        monitor.boostRefresh()
        suppressManualApply = true
        settings.manualPercent = percent
        suppressManualApply = false
        if isWriting, settings.controlMode == .manual {
            // 正在交还系统：先记下用户的选择并立即高亮，交还一结束就执行。
            manualIntentAfterRestore = percent
            isManualControlActive = true
            return
        }
        if settings.controlMode == .manual {
            applyManualPercentNow()
        } else {
            // 模式切换的监听会立即应用当前手动百分比。
            settings.controlMode = .manual
        }
    }

    func applyManualPercentNow() {
        guard helperReady else {
            lastActionMessage = helperStatusSummary
            return
        }
        let percent = manualDisplayPercent
        isManualControlActive = true
        applyManualPercent(percent)
    }

    /// “系统”档两段式交还：先把风扇降到最低转速并保持转动（随后选别的档位约 2 秒
    /// 就能到位，不用等风扇从停转唤醒），5 秒内没有其他操作再完全交给 macOS，
    /// 低温时风扇可以停转。“系统”立即高亮。
    func selectSystemPreset() {
        guard helperReady else {
            lastActionMessage = helperStatusSummary
            return
        }
        guard !isWriting else { return }
        log.info("user selected system control; staging at minimum speed before handoff")
        monitor.boostRefresh()
        systemHandoffTask?.cancel()
        let floor = ManualPreset.quiet.percent(in: manualPercentRange)
        suppressManualApply = true
        settings.manualPercent = floor
        suppressManualApply = false
        isManualControlActive = false
        applyManualPercent(floor)
        systemHandoffTask = Task { [weak self] in
            try? await Task.sleep(nanoseconds: UInt64(Self.systemHandoffDelaySeconds * 1_000_000_000))
            guard !Task.isCancelled, let self else { return }
            self.systemHandoffTask = nil
            self.log.info("no further input; handing fans to macOS")
            self.restoreAutomatic()
        }
    }

    func restoreAutomatic() {
        systemHandoffTask?.cancel()
        systemHandoffTask = nil
        guard helperReady else {
            lastActionMessage = helperStatusSummary
            return
        }
        guard !isWriting else { return }
        log.info("user selected system control")
        monitor.boostRefresh()
        manualApplyTask?.cancel()
        stopCurveRun()
        curveSuspended = true
        pendingFanTargetApplyPercent = nil
        manualIntentAfterRestore = nil
        let wasManualActive = isManualControlActive
        // 立即高亮“系统”，不等助手返回。
        isManualControlActive = false
        isWriting = true
        lastActionMessage = "status.restoring_automatic".localized
        Task {
            var restored = false
            do {
                lastActionMessage = try await helperService.restoreAutomatic()
                restored = true
                didRunLiveControl = false
                monitor.refresh()
            } catch {
                lastActionMessage = error.localizedDescription
                log.error("restore automatic failed: \(error.localizedDescription, privacy: .public)")
            }
            isWriting = false
            if let intent = manualIntentAfterRestore {
                // 交还过程中用户已经选了新的档位：直接接管，不再重置滑块。
                manualIntentAfterRestore = nil
                log.info("applying manual target queued during restore percent=\(intent, privacy: .public)")
                suppressManualApply = true
                settings.manualPercent = intent
                suppressManualApply = false
                applyManualPercentNow()
            } else if restored {
                resetManualSliderToAutomatic()
            } else {
                isManualControlActive = wasManualActive
            }
        }
    }

    func setDangerousRangesUnlocked(_ unlocked: Bool) {
        guard !isWriting else { return }
        settings.dangerousRangesUnlocked = unlocked
    }

    func startCurveRun() {
        guard helperReady else {
            lastActionMessage = helperStatusSummary
            return
        }

        curveSuspended = false
        curveSyncTask?.cancel()
        curveSyncTask = nil
        triggerCurveEvaluation()
    }

    /// 始终通过异步 Task 触发评估：当由 @Published 的 willSet（如切到曲线模式）
    /// 同步调用时，Task 会在下一拍 runloop 读取到已提交的 settings.controlMode、
    /// isWriting 与最新温度，不会因读到旧值而静默丢弃。
    private func triggerCurveEvaluation(for temperatureCelsius: Double? = nil) {
        Task { [weak self] in
            guard let self else { return }
            let temperature = temperatureCelsius ?? self.monitor.snapshot.temperatureCelsius
            guard let percent = self.effectiveCurveTargetPercent(for: temperature) else { return }
            await self.applyCurveTargetIfNeeded(percent: percent)
        }
    }

    func setLaunchAtLogin(_ enabled: Bool) {
        do {
            try loginManager.setEnabled(enabled)
            lastActionMessage = enabled ? "status.login_enabled".localized : "status.login_disabled".localized
        } catch {
            loginManager.refresh()
            lastActionMessage = "status.login_failed".localized(error.localizedDescription)
        }
    }

    func openSettings(tab: SettingsTab = .general) {
        presentSettings?(tab)
    }

    func quit() {
        NSApp.terminate(nil)
    }

    var needsHelperCoordinationOnQuit: Bool {
        didRunLiveControl && helperReady
    }

    /// Runs the quit-time helper handshake — restore automatic, or only
    /// disarm the helper's dead-man watchdog when the user keeps manual
    /// control on quit. `timeoutSeconds` only bounds the wait for the first
    /// result: the task group still awaits the helper child, so a wedged XPC
    /// connection adds that command's own timeout on top.
    func coordinateHelperForQuit(timeoutSeconds: Double = 2) async {
        stopCurveRun()
        manualApplyTask?.cancel()
        let service = helperService
        let restoresAutomatic = settings.restoreAutomaticOnQuit
        await withTaskGroup(of: Void.self) { group in
            group.addTask { @MainActor in
                if restoresAutomatic {
                    _ = try? await service.restoreAutomatic()
                } else {
                    await service.disarmWatchdog()
                }
            }
            group.addTask {
                try? await Task.sleep(nanoseconds: UInt64(timeoutSeconds * 1_000_000_000))
            }
            await group.next()
            group.cancelAll()
        }
    }

    func estimatedRPM(for percent: Double) -> Double? {
        targetRPM(percent: boundedManualPercent(percent))
    }

    /// Raw percent-to-RPM conversion for the curve editor (bubble, axis, and
    /// point editor); unlike `estimatedRPM(for:)` it does not clamp the percent
    /// to the manual range, so axis ticks map honestly.
    func rpmEquivalent(for percent: Double) -> Double? {
        targetRPM(percent: percent)
    }

    private func targetRPM(percent: Double) -> Double? {
        guard let fan = monitor.snapshot.fan else { return nil }
        return try? targetRules.targetRPM(forPercent: percent, fan: fan)
    }

    private func bindManualSlider() {
        settings.$manualPercent
            .dropFirst()
            .sink { [weak self] percent in
                self?.scheduleManualApply(percent: percent)
            }
            .store(in: &cancellables)
    }

    private func bindControlMode() {
        settings.$controlMode
            .dropFirst()
            .removeDuplicates()
            .sink { [weak self] mode in
                self?.handleControlModeChange(mode)
            }
            .store(in: &cancellables)
    }

    private func bindDangerousRanges() {
        settings.$dangerousRangesUnlocked
            .dropFirst()
            .removeDuplicates()
            .sink { [weak self] unlocked in
                self?.reclampManualTarget(dangerousUnlocked: unlocked)
            }
            .store(in: &cancellables)
    }

    /// `$dangerousRangesUnlocked` publishes on willSet: the range must come from
    /// the received value, never read back from the store.
    private func reclampManualTarget(dangerousUnlocked: Bool) {
        let range = targetRules.manualPercentRange(
            fans: monitor.snapshot.fans,
            dangerousUnlocked: dangerousUnlocked
        )
        let clamped = min(max(settings.manualPercent, range.lowerBound), range.upperBound)
        let didClamp = clamped != settings.manualPercent
        if didClamp {
            suppressManualApply = true
            settings.manualPercent = clamped
            suppressManualApply = false
        }

        if settings.controlMode == .manual {
            guard didClamp, isManualControlActive, helperReady else { return }
            applyManualPercentNow()
        } else if settings.controlMode == .curve, !curveSuspended, helperReady {
            // 解锁/锁定极限区间后立即按新上下限重算曲线目标。
            DispatchQueue.main.async { [weak self] in
                guard let self else { return }
                self.triggerCurveEvaluation(for: self.monitor.snapshot.temperatureCelsius)
            }
        }
    }

    private func bindHelperReadiness() {
        helperService.$state
            .removeDuplicates()
            .sink { [weak self] state in
                guard state == .ready else { return }
                // $state publishes on willSet, so helperReady still reads the
                // old value here; hop one runloop to act on the committed one.
                DispatchQueue.main.async {
                    self?.activateSelectedModeAfterHelperReady()
                }
            }
            .store(in: &cancellables)
    }

    private func bindCurveSnapshot() {
        // 单一事件流驱动曲线：由 monitor.$snapshot（温度/风扇变化）与 curvePoints 变更
        // 直接触发评估，不再额外运行每秒一次的 Task.sleep 轮询循环。
        monitor.$snapshot
            .sink { [weak self] snapshot in
                guard let self,
                    self.settings.controlMode == .curve,
                    !self.curveSuspended,
                    self.helperReady,
                    !self.isWriting,
                    let percent = self.effectiveCurveTargetPercent(for: snapshot.temperatureCelsius)
                else {
                    return
                }
                Task {
                    await self.applyCurveTargetIfNeeded(percent: percent)
                }
            }
            .store(in: &cancellables)

        settings.$curvePoints
            .dropFirst()
            .sink { [weak self] _ in
                // @Published 在 willSet 发出，跳一拍 runloop 读取已提交的新 curve。
                DispatchQueue.main.async {
                    guard let self else { return }
                    self.triggerCurveEvaluation(for: self.monitor.snapshot.temperatureCelsius)
                }
            }
            .store(in: &cancellables)
    }

    private func bindControlTick() {
        settings.$controlTickSeconds
            .removeDuplicates()
            .sink { [weak self] seconds in
                self?.monitor.setRefreshInterval(seconds: seconds)
                self?.systemStats.setRefreshInterval(seconds: seconds)
            }
            .store(in: &cancellables)
    }

    /// The system stats monitor only runs while at least one menu bar module
    /// (CPU, RAM, network) is enabled; the Display previews run on simulated
    /// data instead.
    private func bindSystemModules() {
        Publishers.CombineLatest3(
            settings.$showsCPUModule,
            settings.$showsMemoryModule,
            settings.$showsNetworkModule
        )
        .map { cpu, memory, network -> SystemStatsMonitor.EnabledMetrics in
            var metrics: SystemStatsMonitor.EnabledMetrics = []
            if cpu { metrics.insert(.cpu) }
            if memory { metrics.insert(.memory) }
            if network { metrics.insert(.network) }
            return metrics
        }
        .removeDuplicates()
        .sink { [weak self] metrics in
            guard let self else { return }
            self.systemStats.update(
                metrics: metrics,
                refreshIntervalSeconds: self.settings.controlTickSeconds
            )
        }
        .store(in: &cancellables)
    }

    private func curveTargetPercent(for temperature: Double?) -> Double? {
        guard let temperature,
            let curve = settings.curve
        else {
            return nil
        }
        return curve.percent(for: temperature)
    }

    private func effectiveCurveTargetPercent(for temperature: Double?) -> Double? {
        guard let percent = curveTargetPercent(for: temperature) else { return nil }
        return boundedManualPercent(percent)
    }

    private func handleControlModeChange(_ mode: FanControlMode) {
        monitor.boostRefresh()
        systemHandoffTask?.cancel()
        systemHandoffTask = nil
        switch mode {
        case .manual:
            pendingModeActivationAfterHelperReady = !helperReady
            stopCurveRun()
            applyManualPercentNow()
        case .curve:
            pendingModeActivationAfterHelperReady = !helperReady
            pendingFanTargetApplyPercent = nil
            lastAppliedCurvePercent = nil
            manualApplyTask?.cancel()
            isManualControlActive = false
            startCurveRun()
        }
    }

    private func activateSelectedModeIfNeeded() {
        guard helperReady else { return }

        switch settings.controlMode {
        case .manual:
            applyManualPercentNow()
        case .curve:
            startCurveRun()
        }
    }

    private func stopCurveRun() {
        curveSyncTask?.cancel()
        curveSyncTask = nil
        lastAppliedCurvePercent = nil
    }

    private func scheduleManualApply(percent: Double) {
        guard !suppressManualApply else { return }
        // 拖动滑块也算“有操作”：取消待执行的系统交还。
        systemHandoffTask?.cancel()
        systemHandoffTask = nil
        guard settings.controlMode == .manual else { return }
        manualApplyTask?.cancel()
        guard helperReady else {
            isManualControlActive = false
            lastActionMessage = helperStatusSummary
            return
        }
        isManualControlActive = true
        let boundedPercent = boundedManualPercent(percent)
        let fireDate = debounceWindow.fireDate(after: Date())
        lastActionMessage = "status.applying_after_slider".localized
        manualApplyTask = Task { [weak self] in
            let delay = max(0, fireDate.timeIntervalSinceNow)
            try? await Task.sleep(nanoseconds: UInt64(delay * 1_000_000_000))
            guard !Task.isCancelled else { return }
            await MainActor.run {
                self?.applyManualPercent(boundedPercent)
            }
        }
    }

    private func boundedManualPercent(_ percent: Double) -> Double {
        min(max(percent, manualPercentRange.lowerBound), manualPercentRange.upperBound)
    }

    private func applyManualPercent(_ percent: Double) {
        Task {
            await applyManualPercentAsync(percent: percent)
        }
    }

    private func applyCurveTargetIfNeeded(percent: Double) async {
        guard settings.controlMode == .curve, !curveSuspended, helperReady, !isWriting else { return }
        let boundedPercent = boundedManualPercent(percent)
        let targetOutOfSync = fanTargetOutOfSync
        guard CurveApplyRules.shouldApply(lastApplied: lastAppliedCurvePercent, target: boundedPercent) || targetOutOfSync else {
            log.debug("curve apply skipped; percent unchanged and fan in sync")
            return
        }
        guard !fanApplyInFlight else {
            pendingFanTargetApplyPercent = boundedPercent
            log.debug("curve apply queued; percent=\(boundedPercent, privacy: .public)")
            return
        }
        log.info(
            "curve applying percent=\(boundedPercent, privacy: .public) targetRPM=\(self.curveTargetRPM ?? -1, privacy: .public) reason=\(targetOutOfSync ? "target-out-of-sync" : "percent-change", privacy: .public)"
        )
        await applyManualPercentAsync(percent: boundedPercent)
    }

    private var fanTargetOutOfSync: Bool {
        guard didRunLiveControl, let percent = currentLivePercent else {
            return false
        }
        // 风扇加速期间转速还没到目标是正常的，不必每秒重写一次；
        // 模式被改回自动或超过宽限期仍对不上，才需要重新写入。
        let now = ProcessInfo.processInfo.systemUptime
        return monitor.snapshot.fans.contains { fan in
            FanContestedRules.isContested(
                mode: fan.mode,
                actualRPM: fan.currentRPM,
                targetRPM: try? targetRules.targetRPM(forPercent: percent, fan: fan),
                secondsSinceTargetChange: now - contestedTargetChangedAt,
                secondsMismatched: contestedMismatchSince.map { now - $0 } ?? 0
            )
        }
    }

    private func bindContestedState() {
        monitor.$snapshot
            .sink { [weak self] snapshot in
                self?.evaluateControlContested(for: snapshot)
            }
            .store(in: &cancellables)
    }

    private func evaluateControlContested(for snapshot: FanSnapshot) {
        // $snapshot publishes on willSet, so derive the live percent from the
        // received snapshot instead of re-reading the stale stored one.
        let livePercent: Double?
        switch settings.controlMode {
        case .manual:
            livePercent = manualDisplayPercent
        case .curve:
            livePercent = effectiveCurveTargetPercent(for: snapshot.temperatureCelsius)
        }
        guard didRunLiveControl, !snapshot.fans.isEmpty, let percent = livePercent else {
            contestedStreak = 0
            contestedSince = nil
            controlContested = false
            // 交还系统后清掉基准，下次接管（哪怕同一档位）重新给加速时间。
            contestedTargetRPM = nil
            contestedMismatchSince = nil
            curveSyncTask?.cancel()
            curveSyncTask = nil
            return
        }
        let now = ProcessInfo.processInfo.systemUptime
        let targets = snapshot.fans.map { try? targetRules.targetRPM(forPercent: percent, fan: $0) }
        // 只有目标转速明显变化（超过判定阈值）才重新开始宽限期，曲线模式下
        // 温度的小幅波动不会一直刷新它。
        if let reference = targets.compactMap({ $0 }).max(),
            contestedTargetRPM.map({ abs($0 - reference) > FanContestedRules.contestedRPMThreshold }) ?? true
        {
            contestedTargetRPM = reference
            contestedTargetChangedAt = now
            // 宽限期基准已刷新，取消旧的一次性复检任务，下面按新宽限期重新排程。
            curveSyncTask?.cancel()
            curveSyncTask = nil
        }
        let mismatched = zip(snapshot.fans, targets).contains { fan, target in
            FanContestedRules.isContested(mode: fan.mode, actualRPM: fan.currentRPM, targetRPM: target)
        }
        if mismatched {
            contestedMismatchSince = contestedMismatchSince ?? now
            scheduleCurveSyncCheckIfNeeded(now: now)
        } else {
            contestedMismatchSince = nil
            curveSyncTask?.cancel()
            curveSyncTask = nil
        }
        let contested = zip(snapshot.fans, targets).contains { fan, target in
            FanContestedRules.isContested(
                mode: fan.mode,
                actualRPM: fan.currentRPM,
                targetRPM: target,
                secondsSinceTargetChange: now - contestedTargetChangedAt,
                secondsMismatched: contestedMismatchSince.map { now - $0 } ?? 0
            )
        }
        if contested {
            contestedStreak += 1
            contestedSince = contestedSince ?? now
        } else {
            contestedStreak = 0
            contestedSince = nil
        }
        let confirmedDuration = contestedSince.map { now - $0 } ?? 0
        controlContested = contestedStreak >= contestedStreakLimit && confirmedDuration >= contestedConfirmSeconds
    }

    /// 宽限期内若转速一直停在错误值、导致 FanMonitor 不再发新快照，
    /// 宽限期满后补跑一次曲线同步，避免漏掉 target-out-of-sync 重写。
    private func scheduleCurveSyncCheckIfNeeded(now: TimeInterval) {
        guard settings.controlMode == .curve, !curveSuspended, curveSyncTask == nil else { return }
        let rampRemaining = FanContestedRules.rampGraceSeconds - (now - contestedTargetChangedAt)
        let mismatchRemaining = contestedMismatchSince.map { FanContestedRules.maxMismatchSeconds - (now - $0) } ?? rampRemaining
        let remaining = max(0.5, min(rampRemaining, mismatchRemaining) + 0.25)
        curveSyncTask = Task { [weak self] in
            try? await Task.sleep(nanoseconds: UInt64(remaining * 1_000_000_000))
            guard !Task.isCancelled, let self else { return }
            self.curveSyncTask = nil
            self.triggerCurveEvaluation()
        }
    }

    private var currentLivePercent: Double? {
        switch settings.controlMode {
        case .manual:
            return manualDisplayPercent
        case .curve:
            return effectiveCurveTargetPercent
        }
    }

    private func applyManualPercentAsync(percent: Double) async {
        guard helperReady else {
            lastActionMessage = helperStatusSummary
            return
        }
        let boundedPercent = boundedManualPercent(percent)
        guard !isWriting else {
            // 交还系统期间的手动请求排队，而不是悄悄丢掉。
            if settings.controlMode == .manual {
                manualIntentAfterRestore = boundedPercent
            }
            return
        }
        let showsApplyingState = settings.controlMode == .manual
        if fanApplyInFlight {
            pendingFanTargetApplyPercent = boundedPercent
            if showsApplyingState {
                lastActionMessage = "status.apply_queued".localized
            }
            return
        }

        fanApplyInFlight = true
        if showsApplyingState {
            isApplyingFanTarget = true
            lastActionMessage = "status.applying".localized
        }
        do {
            let result = try await helperService.setPercent(
                boundedPercent,
                allowDangerous: settings.dangerousRangesUnlocked,
                allowZero: boundedPercent == 0 && settings.dangerousRangesUnlocked
            )
            log.info(
                "fan target applied mode=\(self.settings.controlMode.rawValue, privacy: .public) percent=\(boundedPercent, privacy: .public) actualRPM=\(result.actualRPM ?? -1, privacy: .public) smcMode=\(result.mode ?? -1, privacy: .public) contested=\(result.contested, privacy: .public)"
            )
            didRunLiveControl = true
            if settings.controlMode == .curve {
                lastAppliedCurvePercent = boundedPercent
            }
            if showsApplyingState {
                lastActionMessage = result.message
            }
            _ = await monitor.refreshNow()
        } catch {
            lastActionMessage = error.localizedDescription
            log.error("fan target apply failed: \(error.localizedDescription, privacy: .public)")
            // 从未成功接管过就别显示为“手动中”，档位高亮要和风扇实际状态一致。
            if settings.controlMode == .manual, !didRunLiveControl {
                isManualControlActive = false
            }
        }
        fanApplyInFlight = false
        if showsApplyingState {
            isApplyingFanTarget = false
        }
        if let pendingPercent = pendingFanTargetApplyPercent {
            pendingFanTargetApplyPercent = nil
            if settings.controlMode == .curve {
                await applyCurveTargetIfNeeded(percent: pendingPercent)
            } else {
                await applyManualPercentAsync(percent: pendingPercent)
            }
        }
    }

    private func resetManualSliderToAutomatic() {
        manualApplyTask?.cancel()
        suppressManualApply = true
        settings.manualPercent = minimumFanPercent
        suppressManualApply = false
        isManualControlActive = false
    }

    private func activateSelectedModeAfterHelperReady() {
        if pendingModeActivationAfterHelperReady {
            pendingModeActivationAfterHelperReady = false
            activateSelectedModeIfNeeded()
            return
        }

        switch settings.controlMode {
        case .manual:
            guard didRunLiveControl else { return }
            log.info("re-applying manual target after helper became ready")
            applyManualPercentNow()
        case .curve:
            guard !curveSuspended else { return }
            log.info("starting persisted curve mode after helper became ready")
            startCurveRun()
        }
    }
}
