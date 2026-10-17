import Combine
import Foundation
import MyFanCore
import UserNotifications
import os

/// 过热提醒：按 `OverheatTracker` 的纯规则跟踪芯片温度，过热时点亮弹出面板横幅，
/// 并在需要时发一条系统通知。
///
/// 通知权限只在真正要用时请求：用户打开开关时，或者第一次需要发通知时；
/// 启动时只静默查询状态，不弹授权框。用户拒绝后只显示面板横幅。
@MainActor
final class OverheatAlertService: NSObject, ObservableObject {
    @Published private(set) var isOverheated = false
    @Published private(set) var notificationsDenied = false

    private let settings: AppSettingsStore
    private var tracker = OverheatTracker()
    private var cancellables = Set<AnyCancellable>()
    /// 只有打包成 .app 运行时才有通知中心；裸可执行文件和测试进程里访问会崩溃。
    private let notificationCenter: UNUserNotificationCenter?
    private let log = Logger(subsystem: "io.github.pandaz519.MyFan", category: "overheat")

    init(settings: AppSettingsStore, monitor: FanMonitor) {
        self.settings = settings
        notificationCenter = Bundle.main.bundleURL.pathExtension == "app" ? .current() : nil
        super.init()
        notificationCenter?.delegate = self
        bind(monitor: monitor)
        refreshAuthorizationStatus()
    }

    /// 推进一次判定。`now` 用系统运行时间（单调递增，睡眠不计时）。
    func evaluate(temperatureCelsius: Double?, now: TimeInterval = ProcessInfo.processInfo.systemUptime) {
        guard settings.overheatAlertsEnabled else { return }
        let shouldNotify = tracker.record(
            temperatureCelsius: temperatureCelsius,
            now: now,
            policy: settings.overheatPolicy
        )
        if tracker.isOverheated != isOverheated {
            isOverheated = tracker.isOverheated
            log.info(
                "overheat \(self.isOverheated ? "began" : "ended", privacy: .public) temp=\(temperatureCelsius ?? -1, privacy: .public)"
            )
        }
        if shouldNotify, let temperatureCelsius {
            deliverNotification(temperatureCelsius: temperatureCelsius)
        }
    }

    /// 静默查询通知授权状态，不会弹授权框。设置页出现时也会调用，
    /// 以便用户在系统设置里改过权限后说明文字能及时更新。
    func refreshAuthorizationStatus() {
        guard let notificationCenter else { return }
        notificationCenter.getNotificationSettings { [weak self] notificationSettings in
            let denied = notificationSettings.authorizationStatus == .denied
            Task { @MainActor in
                self?.notificationsDenied = denied
            }
        }
    }

    private func bind(monitor: FanMonitor) {
        // $snapshot 在 willSet 时发出：只用收到的快照，不回读 monitor.snapshot。
        monitor.$snapshot
            .sink { [weak self] snapshot in
                self?.evaluate(temperatureCelsius: snapshot.temperatureCelsius)
            }
            .store(in: &cancellables)

        settings.$overheatAlertsEnabled
            .dropFirst()
            .removeDuplicates()
            .sink { [weak self] enabled in
                guard let self else { return }
                if enabled {
                    self.requestAuthorizationIfNeeded()
                } else {
                    self.tracker.reset()
                    self.isOverheated = false
                }
            }
            .store(in: &cancellables)
    }

    private func requestAuthorizationIfNeeded(then deliver: (() -> Void)? = nil) {
        guard let notificationCenter else { return }
        notificationCenter.getNotificationSettings { [weak self] notificationSettings in
            let status = notificationSettings.authorizationStatus
            Task { @MainActor in
                guard let self else { return }
                switch status {
                case .notDetermined:
                    self.requestAuthorization(then: deliver)
                case .denied:
                    self.notificationsDenied = true
                default:
                    self.notificationsDenied = false
                    deliver?()
                }
            }
        }
    }

    private func requestAuthorization(then deliver: (() -> Void)?) {
        guard let notificationCenter else { return }
        notificationCenter.requestAuthorization(options: [.alert, .sound]) { [weak self] granted, error in
            Task { @MainActor in
                guard let self else { return }
                if let error {
                    self.log.error("notification authorization failed: \(error.localizedDescription, privacy: .public)")
                }
                self.notificationsDenied = !granted
                if granted {
                    deliver?()
                }
            }
        }
    }

    private func deliverNotification(temperatureCelsius: Double) {
        guard notificationCenter != nil else { return }
        let unit = settings.temperatureUnit
        let content = UNMutableNotificationContent()
        content.title = "overheat.notification.title".localized
        content.body = "overheat.notification.body".localized(
            AppFormatters.temperature(temperatureCelsius, unit: unit),
            AppFormatters.temperature(settings.overheatThresholdCelsius, unit: unit)
        )
        content.sound = .default
        let request = UNNotificationRequest(identifier: "overheat-alert", content: content, trigger: nil)

        requestAuthorizationIfNeeded { [weak self] in
            self?.notificationCenter?.add(request) { error in
                guard let error else { return }
                Logger(subsystem: "io.github.pandaz519.MyFan", category: "overheat")
                    .error("overheat notification failed: \(error.localizedDescription, privacy: .public)")
            }
        }
    }
}

extension OverheatAlertService: UNUserNotificationCenterDelegate {
    /// 菜单栏应用打开弹出面板或设置窗口时处于前台；没有这个回调，
    /// 系统会把前台通知静默吞掉。
    nonisolated func userNotificationCenter(
        _ center: UNUserNotificationCenter,
        willPresent notification: UNNotification,
        withCompletionHandler completionHandler: @escaping (UNNotificationPresentationOptions) -> Void
    ) {
        completionHandler([.banner, .sound])
    }
}
