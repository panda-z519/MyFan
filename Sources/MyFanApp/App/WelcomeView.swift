import SwiftUI

enum WelcomeStep: Hashable {
    case fanControl
    case openAtLogin
    case done
}

/// 欢迎/安装引导：左侧品牌与步骤进度栏，右侧当前步骤内容。固定深色仪表盘风格。
struct WelcomeView: View {
    @ObservedObject var model: AppModel
    @ObservedObject var helperService: HelperCommandService
    @ObservedObject var loginManager: LaunchAtLoginManager
    @ObservedObject var monitor: FanMonitor
    let steps: [WelcomeStep]
    let finish: () -> Void

    @State private var index: Int

    init(
        model: AppModel,
        helperService: HelperCommandService,
        loginManager: LaunchAtLoginManager,
        monitor: FanMonitor,
        steps: [WelcomeStep],
        initialIndex: Int = 0,
        finish: @escaping () -> Void
    ) {
        self.model = model
        self.helperService = helperService
        self.loginManager = loginManager
        self.monitor = monitor
        self.steps = steps
        self.finish = finish
        _index = State(initialValue: initialIndex)
    }

    static let railWidth: CGFloat = 248

    private var step: WelcomeStep {
        steps[min(index, steps.count - 1)]
    }

    private var isFirstRun: Bool {
        steps.contains(.done)
    }

    var body: some View {
        HStack(spacing: 0) {
            rail
            Rectangle()
                .fill(Theme.HUD.cardStroke)
                .frame(width: 1)
            content
        }
        .frame(width: WelcomeWindowController.contentSize.width, height: WelcomeWindowController.contentSize.height)
        .foregroundStyle(Theme.HUD.textPrimary)
        .background(HUDPanelBackground(glow: step.glow))
        .environment(\.colorScheme, .dark)
        .ignoresSafeArea()
        .tint(Theme.accent)
        .onChange(of: helperService.state) { state in
            guard step == .fanControl, state == .ready else { return }
            NSApp.activate(ignoringOtherApps: true)
            DispatchQueue.main.asyncAfter(deadline: .now() + 1.2) {
                if step == .fanControl, steps.count > 1 { advance() }
            }
        }
        .onChange(of: monitor.snapshot.isFanless) { fanless in
            if fanless, step == .fanControl, steps.count > 1 { advance() }
        }
    }

    // MARK: - Rail

    /// 左栏：应用身份、步骤列表、进度。
    private var rail: some View {
        VStack(alignment: .leading, spacing: 0) {
            VStack(alignment: .leading, spacing: 14) {
                HUDBrandMark(size: 56)
                VStack(alignment: .leading, spacing: 6) {
                    Text((isFirstRun ? "welcome.title" : "welcome.fan.setup_title").localized)
                        .font(.system(size: 19, weight: .bold))
                        .fixedSize(horizontal: false, vertical: true)
                    Text((isFirstRun ? "welcome.subtitle" : "welcome.fan.setup_subtitle").localized)
                        .font(.callout)
                        .foregroundStyle(Theme.HUD.textSecondary)
                        .fixedSize(horizontal: false, vertical: true)
                }
            }

            Text("welcome.rail.setup".localized.uppercased())
                .font(.caption2.weight(.semibold))
                .tracking(1.2)
                .foregroundStyle(Theme.HUD.textTertiary)
                .padding(.top, 30)
                .padding(.bottom, 12)

            VStack(alignment: .leading, spacing: 0) {
                ForEach(Array(steps.enumerated()), id: \.element) { offset, item in
                    RailStepRow(
                        number: offset + 1,
                        title: item.railTitle.localized,
                        icon: item.icon,
                        state: offset < index ? .complete : (offset == index ? .current : .upcoming),
                        showsConnector: offset < steps.count - 1
                    )
                }
            }
            .animation(Theme.Anim.content, value: index)

            Spacer(minLength: 16)

            VStack(alignment: .leading, spacing: 8) {
                Text("welcome.step_count".localized(index + 1, steps.count))
                    .font(.caption.monospacedDigit())
                    .foregroundStyle(Theme.HUD.textSecondary)
                HUDProgressBar(fraction: Double(index + 1) / Double(max(steps.count, 1)), height: 4)
            }
            .accessibilityElement(children: .ignore)
            .accessibilityLabel("welcome.step_count".localized(index + 1, steps.count))
        }
        .padding(.horizontal, 22)
        .padding(.top, 44)
        .padding(.bottom, 24)
        .frame(width: Self.railWidth, alignment: .leading)
        .frame(maxHeight: .infinity, alignment: .topLeading)
        .background(Color.black.opacity(0.22))
    }

    // MARK: - Content

    private var content: some View {
        VStack(alignment: .leading, spacing: 20) {
            StepHeading(step: step)
            Group {
                switch step {
                case .fanControl:
                    fanControlStep
                case .openAtLogin:
                    openAtLoginStep
                case .done:
                    doneStep
                }
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
            .transition(.asymmetric(insertion: .move(edge: .trailing), removal: .move(edge: .leading)).combined(with: .opacity))
            .id(step)
            footer
        }
        .padding(.horizontal, 30)
        .padding(.top, 44)
        .padding(.bottom, 24)
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        .clipped()
    }

    // MARK: - Fan control

    private var fanControlStep: some View {
        VStack(alignment: .leading, spacing: 14) {
            LoginItemsGuide(isWaiting: !helperService.isReady)
            WelcomeFanStatus(state: helperService.state, summary: helperService.statusSummary)
                .animation(Theme.Anim.mode, value: helperService.state)
        }
    }

    // MARK: - Open at login

    private var openAtLoginStep: some View {
        VStack(alignment: .leading, spacing: 14) {
            LoginItemsGuide(section: .openAtLogin, isWaiting: !loginManager.isEnabled)
            if loginManager.isEnabled {
                StatusStrip(icon: .checkCircle, text: "welcome.login.enabled".localized, tint: Theme.HUD.green)
                    .transition(.opacity)
            }
        }
        .animation(Theme.Anim.mode, value: loginManager.isEnabled)
    }

    // MARK: - Done

    private var doneStep: some View {
        VStack(alignment: .leading, spacing: 10) {
            TipCard(icon: .fan, text: "welcome.done.fan", tint: Theme.HUD.cool)
            TipCard(icon: .chart, text: "welcome.done.modules", tint: Theme.HUD.violetLight)
            TipCard(icon: .command, text: "welcome.done.drag", tint: Theme.HUD.warm)
        }
    }

    // MARK: - Footer

    private var footer: some View {
        HStack(spacing: 10) {
            if let secondary = secondaryAction {
                Button(secondary.title.localized, action: secondary.run)
                    .buttonStyle(HUDButtonStyle(tint: Theme.HUD.textSecondary))
            }
            Spacer(minLength: 0)
            Button(action: primaryAction.run) {
                HStack(spacing: 6) {
                    Text(primaryAction.title.localized)
                    MyFanIcon(step == .done ? .sparkle : .arrowRight, size: 13)
                }
                .frame(minWidth: 150)
            }
            .buttonStyle(NeonPrimaryButtonStyle(tint: step.glow))
            .keyboardShortcut(.defaultAction)
            .disabled(primaryAction.isDisabled)
        }
    }

    private struct Action {
        let title: String
        var isDisabled = false
        let run: () -> Void
    }

    private var primaryAction: Action {
        switch step {
        case .fanControl:
            switch helperService.state {
            case .ready:
                return Action(title: steps.count > 1 ? "welcome.continue" : "welcome.done_button", run: advance)
            case .needsApproval:
                return Action(title: "welcome.fan.open_settings", run: model.openLoginItemsSettings)
            case .unknown, .reloading:
                return Action(title: "welcome.fan.allow", isDisabled: true, run: {})
            case .needsAuthorization, .stale, .unavailable, .failed:
                return Action(title: "welcome.fan.allow", isDisabled: model.isWriting, run: model.authorizeHelper)
            }
        case .openAtLogin:
            if loginManager.isEnabled {
                return Action(title: "welcome.continue", run: advance)
            }
            return Action(title: "welcome.login.enable") {
                model.setLaunchAtLogin(true)
                if loginManager.isEnabled {
                    DispatchQueue.main.asyncAfter(deadline: .now() + 0.8) { advance() }
                }
            }
        case .done:
            return Action(title: "welcome.start", run: finish)
        }
    }

    private var secondaryAction: Action? {
        switch step {
        case .fanControl:
            guard !helperService.isReady else { return nil }
            return Action(title: steps.count > 1 ? "welcome.skip" : "welcome.close", run: advance)
        case .openAtLogin:
            guard !loginManager.isEnabled else { return nil }
            return Action(title: "welcome.not_now", run: advance)
        case .done:
            return nil
        }
    }

    private func advance() {
        guard index + 1 < steps.count else {
            finish()
            return
        }
        withAnimation(Theme.Anim.content) {
            index += 1
        }
    }
}

extension WelcomeStep {
    fileprivate var icon: MyFanGlyph {
        switch self {
        case .fanControl: .fan
        case .openAtLogin: .login
        case .done: .checkCircle
        }
    }

    fileprivate var railTitle: String {
        switch self {
        case .fanControl: "welcome.fan.title"
        case .openAtLogin: "welcome.login.title"
        case .done: "welcome.done.title"
        }
    }

    fileprivate var message: String {
        switch self {
        case .fanControl: "welcome.fan.body"
        case .openAtLogin: "welcome.login.body"
        case .done: "welcome.done.body"
        }
    }

    /// 每一步的光晕与主按钮颜色。
    fileprivate var glow: Color {
        switch self {
        case .fanControl: Theme.HUD.cool
        case .openAtLogin: Theme.HUD.violet
        case .done: Theme.HUD.green
        }
    }
}

/// 助手状态提示，按状态着色。
struct WelcomeFanStatus: View {
    let state: HelperCommandService.HelperState
    let summary: String

    var body: some View {
        switch state {
        case .ready:
            StatusStrip(icon: .checkCircle, text: "welcome.fan.ready".localized, tint: Theme.HUD.green)
        case .needsApproval:
            StatusStrip(
                text: "welcome.fan.waiting".localized(SystemSettingsLabels.backgroundActivity),
                tint: Theme.HUD.cool,
                showsProgress: true
            )
        case .unknown, .reloading:
            StatusStrip(text: "welcome.fan.working".localized, tint: Theme.HUD.textSecondary, showsProgress: true)
        case .needsAuthorization:
            StatusStrip(
                icon: .info,
                text: "welcome.fan.what_happens".localized(SystemSettingsLabels.backgroundActivity),
                tint: Theme.HUD.textSecondary
            )
        case .stale, .unavailable, .failed:
            StatusStrip(icon: .warning, text: summary, tint: Theme.HUD.warm)
        }
    }
}

/// 状态条：左侧色条 + 图标或转圈 + 文案。
private struct StatusStrip: View {
    var icon: MyFanGlyph?
    let text: String
    let tint: Color
    var showsProgress = false

    var body: some View {
        HStack(alignment: .top, spacing: 10) {
            Group {
                if showsProgress {
                    ProgressView().controlSize(.small)
                } else if let icon {
                    MyFanIcon(icon, size: 16)
                        .foregroundStyle(tint)
                }
            }
            .frame(width: 18, height: 18)
            Text(text)
                .font(.callout)
                .foregroundStyle(tint == Theme.HUD.textSecondary ? Theme.HUD.textSecondary : Theme.HUD.textPrimary)
                .fixedSize(horizontal: false, vertical: true)
            Spacer(minLength: 0)
        }
        .padding(.leading, 14)
        .padding(.trailing, 12)
        .padding(.vertical, 10)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(
            RoundedRectangle(cornerRadius: Theme.HUD.Radius.control, style: .continuous)
                .fill(tint.opacity(0.08))
        )
        .overlay(alignment: .leading) {
            Capsule()
                .fill(tint)
                .frame(width: 3)
                .padding(.vertical, 8)
                .shadow(color: tint.opacity(0.6), radius: 3)
        }
        .overlay(
            RoundedRectangle(cornerRadius: Theme.HUD.Radius.control, style: .continuous)
                .strokeBorder(tint.opacity(0.22), lineWidth: 1)
        )
    }
}

/// 右栏标题：发光图标块 + 大标题 + 说明。
private struct StepHeading: View {
    let step: WelcomeStep

    var body: some View {
        HStack(alignment: .top, spacing: 14) {
            MyFanIcon(step.icon, size: 24)
                .foregroundStyle(Color.black.opacity(0.82))
                .frame(width: 44, height: 44)
                .background(
                    RoundedRectangle(cornerRadius: 13, style: .continuous)
                        .fill(
                            LinearGradient(
                                colors: [step.glow, step.glow.opacity(0.7)],
                                startPoint: .topLeading,
                                endPoint: .bottomTrailing
                            )
                        )
                        .shadow(color: step.glow.opacity(0.5), radius: 10)
                )
            VStack(alignment: .leading, spacing: 5) {
                Text(step.railTitle.localized)
                    .font(.system(size: 22, weight: .bold))
                Text(step.message.localized)
                    .font(.callout)
                    .foregroundStyle(Theme.HUD.textSecondary)
                    .fixedSize(horizontal: false, vertical: true)
            }
        }
    }
}

/// 左栏的一个步骤：序号圆点、标题、竖向连接线。
private struct RailStepRow: View {
    enum State { case complete, current, upcoming }

    let number: Int
    let title: String
    let icon: MyFanGlyph
    let state: State
    let showsConnector: Bool

    var body: some View {
        HStack(alignment: .top, spacing: 12) {
            VStack(spacing: 0) {
                badge
                if showsConnector {
                    Rectangle()
                        .fill(state == .complete ? Theme.HUD.green.opacity(0.6) : Theme.HUD.track)
                        .frame(width: 2, height: 26)
                }
            }
            VStack(alignment: .leading, spacing: 2) {
                Text(title)
                    .font(.callout.weight(state == .current ? .semibold : .regular))
                    .foregroundStyle(state == .upcoming ? Theme.HUD.textTertiary : Theme.HUD.textPrimary)
                    .lineLimit(1)
                    .minimumScaleFactor(0.85)
            }
            .padding(.top, 4)
        }
    }

    private var badge: some View {
        ZStack {
            Circle()
                .fill(fill)
            Circle()
                .strokeBorder(stroke, lineWidth: 1.5)
            if state == .complete {
                MyFanIcon(.check, size: 13)
                    .foregroundStyle(Color.black.opacity(0.8))
            } else {
                Text("\(number)")
                    .font(.system(size: 12, weight: .bold, design: .rounded))
                    .foregroundStyle(state == .current ? Theme.HUD.cool : Theme.HUD.textTertiary)
            }
        }
        .frame(width: 26, height: 26)
        .shadow(color: state == .current ? Theme.HUD.cool.opacity(0.55) : .clear, radius: 6)
    }

    private var fill: Color {
        switch state {
        case .complete: Theme.HUD.green
        case .current: Theme.HUD.cool.opacity(0.14)
        case .upcoming: Color.white.opacity(0.03)
        }
    }

    private var stroke: Color {
        switch state {
        case .complete: Theme.HUD.green
        case .current: Theme.HUD.cool
        case .upcoming: Theme.HUD.cardStroke
        }
    }
}

/// 完成页的小技巧卡片。
private struct TipCard: View {
    let icon: MyFanGlyph
    let text: String
    let tint: Color

    var body: some View {
        HStack(spacing: 12) {
            MyFanIcon(icon, size: 18)
                .foregroundStyle(tint)
                .frame(width: 34, height: 34)
                .background(
                    RoundedRectangle(cornerRadius: 9, style: .continuous)
                        .fill(tint.opacity(0.12))
                )
            Text(text.localized)
                .font(.callout)
                .fixedSize(horizontal: false, vertical: true)
            Spacer(minLength: 0)
        }
        .padding(12)
        .frame(maxWidth: .infinity, alignment: .leading)
        .hudCard()
    }
}

/// 霓虹主按钮：渐变填充 + 外发光；自绘以保证固定深色下的一致外观。
private struct NeonPrimaryButtonStyle: ButtonStyle {
    let tint: Color

    func makeBody(configuration: Configuration) -> some View {
        NeonBody(configuration: configuration, tint: tint)
    }

    private struct NeonBody: View {
        let configuration: ButtonStyle.Configuration
        let tint: Color
        @Environment(\.isEnabled) private var isEnabled
        @SwiftUI.State private var isHovered = false

        var body: some View {
            configuration.label
                .font(.callout.weight(.semibold))
                .foregroundStyle(Color.black.opacity(0.85))
                .padding(.horizontal, 16)
                .frame(height: 34)
                .background(
                    RoundedRectangle(cornerRadius: Theme.HUD.Radius.control, style: .continuous)
                        .fill(
                            LinearGradient(
                                colors: [tint, tint.opacity(0.72)],
                                startPoint: .topLeading,
                                endPoint: .bottomTrailing
                            )
                        )
                        .brightness(isHovered && isEnabled ? 0.06 : 0)
                        .shadow(color: tint.opacity(isEnabled ? 0.5 : 0), radius: 10)
                )
                .scaleEffect(configuration.isPressed ? 0.97 : 1)
                .opacity(isEnabled ? 1 : 0.4)
                .contentShape(RoundedRectangle(cornerRadius: Theme.HUD.Radius.control, style: .continuous))
                .onHover { hovering in
                    withAnimation(Theme.Anim.easeOut) { isHovered = hovering }
                }
                .animation(Theme.Anim.hover, value: configuration.isPressed)
        }
    }
}

/// 品牌标志：直接显示应用图标，带一圈与界面一致的青色光晕。
/// 欢迎页、设置侧栏、关于窗口和登录项示意图共用。
/// 注意：直接运行未打包的二进制时，系统给不出应用图标，这里会显示通用图标；装好的 .app 正常。
struct HUDBrandMark: View {
    var size: CGFloat = 44
    var glows = true

    var body: some View {
        Image(nsImage: NSApp.applicationIconImage)
            .resizable()
            .interpolation(.high)
            .scaledToFit()
            // 图标四周自带约 10% 的透明边，放大一点让视觉尺寸与原先一致。
            .frame(width: size * 1.2, height: size * 1.2)
            .frame(width: size, height: size)
            .shadow(color: Theme.HUD.cool.opacity(glows ? 0.4 : 0), radius: size * 0.2)
            .accessibilityHidden(true)
    }
}
