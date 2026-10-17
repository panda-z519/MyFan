import SwiftUI

struct SettingsView: View {
    @ObservedObject var model: AppModel
    @ObservedObject private var settings: AppSettingsStore
    @ObservedObject private var loginManager: LaunchAtLoginManager
    @ObservedObject private var helperService: HelperCommandService
    @ObservedObject private var localization = LocalizationManager.shared
    @Environment(\.dismiss) private var dismiss
    @State private var selectedTab: SettingsTab

    private let onShowWelcome: () -> Void
    private let onClose: (() -> Void)?

    init(model: AppModel, initialTab: SettingsTab = .general, onShowWelcome: @escaping () -> Void = {}, onClose: (() -> Void)? = nil) {
        self.model = model
        self.onShowWelcome = onShowWelcome
        self.onClose = onClose
        _settings = ObservedObject(initialValue: model.settings)
        _loginManager = ObservedObject(initialValue: model.loginManager)
        _helperService = ObservedObject(initialValue: model.helperService)
        _selectedTab = State(initialValue: initialTab)
    }

    var body: some View {
        HStack(spacing: 0) {
            sidebar
            tabStack
                .padding(.leading, SettingsLayout.leadingPadding)
                .padding(.trailing, SettingsLayout.trailingPadding)
                .padding(.top, SettingsLayout.topInset)
                .padding(.bottom, 18)
        }
        .frame(width: SettingsLayout.windowSize.width, height: SettingsLayout.windowSize.height)
        .foregroundStyle(Theme.HUD.textPrimary)
        .background(HUDPanelBackground(glow: Theme.HUD.cool))
        .environment(\.colorScheme, .dark)
        .tint(Theme.accent)
        .id(localization.language)
    }

    /// 左侧导航：品牌区、四个标签页、底部关闭按钮。
    private var sidebar: some View {
        VStack(alignment: .leading, spacing: 18) {
            HStack(spacing: 10) {
                HUDBrandMark(size: 36)
                VStack(alignment: .leading, spacing: 1) {
                    Text("MyFan")
                        .font(.headline)
                    Text("popover.settings".localized)
                        .font(.caption)
                        .foregroundStyle(Theme.HUD.textSecondary)
                }
            }
            .padding(.horizontal, 6)

            VStack(spacing: 4) {
                ForEach(SettingsTab.allCases) { tab in
                    SettingsSidebarRow(tab: tab, isSelected: selectedTab == tab) {
                        selectedTab = tab
                    }
                }
            }

            Spacer(minLength: 0)

            closeButton
                .frame(maxWidth: .infinity)
        }
        .padding(.horizontal, 12)
        .padding(.top, SettingsLayout.topInset + 6)
        .padding(.bottom, 16)
        .frame(width: SettingsLayout.sidebarWidth)
        .frame(maxHeight: .infinity)
        .background(Color.black.opacity(0.28))
        .overlay(alignment: .trailing) {
            Rectangle()
                .fill(Theme.HUD.cardStroke)
                .frame(width: 1)
        }
        .animation(Theme.Anim.spring, value: selectedTab)
    }

    private var closeButton: some View {
        Button(action: closeSettingsWindow) {
            Text("settings.close".localized)
                .frame(maxWidth: .infinity)
        }
        .buttonStyle(HUDButtonStyle(tint: Theme.HUD.textSecondary))
    }

    private var tabStack: some View {
        ZStack(alignment: .top) {
            tabContent(
                GeneralSettingsTab(
                    settings: settings,
                    loginManager: loginManager,
                    setLaunchAtLogin: model.setLaunchAtLogin,
                    onShowWelcome: onShowWelcome
                ),
                tab: .general
            )
            tabContent(
                ControlSettingsTab(
                    model: model,
                    settings: settings,
                    monitor: model.monitor,
                    helperService: helperService,
                    isActive: selectedTab == .control
                ),
                tab: .control
            )
            tabContent(
                DisplaySettingsTab(
                    settings: settings,
                    monitor: model.monitor,
                    isActive: selectedTab == .display
                ),
                tab: .display
            )
            tabContent(
                SafetySettingsTab(
                    model: model,
                    settings: settings,
                    helperService: helperService,
                    isActive: selectedTab == .safety
                ),
                tab: .safety
            )
        }
    }

    // Tabs stay alive behind an opacity toggle so per-tab state (scroll
    // position, pending edits) survives switching; only the active tab is
    // visible and hit-testable.
    private func tabContent(_ content: some View, tab: SettingsTab) -> some View {
        let isSelected = selectedTab == tab
        return
            content
            .frame(width: SettingsLayout.contentWidth)
            .frame(maxHeight: .infinity, alignment: .top)
            .opacity(isSelected ? 1 : 0)
            .scaleEffect(isSelected ? 1 : 0.98)
            .allowsHitTesting(isSelected)
            .accessibilityHidden(!isSelected)
            .animation(Theme.Anim.smooth, value: selectedTab)
    }

    private func closeSettingsWindow() {
        if let onClose {
            onClose()
        } else {
            dismiss()
        }
    }
}

/// 侧边栏里的一个标签页：图标方块 + 标题，选中时发光并带左侧指示条。
private struct SettingsSidebarRow: View {
    let tab: SettingsTab
    let isSelected: Bool
    let action: () -> Void

    @State private var isHovered = false

    var body: some View {
        Button(action: action) {
            HStack(spacing: 10) {
                MyFanIcon(tab.icon, size: 15)
                    .foregroundStyle(isSelected ? Color.black.opacity(0.8) : Theme.HUD.textSecondary)
                    .frame(width: 28, height: 28)
                    .background(
                        RoundedRectangle(cornerRadius: 8, style: .continuous)
                            .fill(
                                isSelected
                                    ? AnyShapeStyle(
                                        LinearGradient(
                                            colors: [Theme.HUD.cool, Theme.HUD.violet],
                                            startPoint: .topLeading,
                                            endPoint: .bottomTrailing
                                        ))
                                    : AnyShapeStyle(Color.white.opacity(0.06))
                            )
                            .shadow(color: isSelected ? Theme.HUD.cool.opacity(0.45) : .clear, radius: 7)
                    )
                Text(tab.label)
                    .font(.callout.weight(isSelected ? .semibold : .regular))
                    .foregroundStyle(isSelected ? Theme.HUD.textPrimary : Theme.HUD.textSecondary)
                Spacer(minLength: 0)
            }
            .padding(.horizontal, 8)
            .padding(.vertical, 6)
            .background(
                RoundedRectangle(cornerRadius: Theme.HUD.Radius.control, style: .continuous)
                    .fill(
                        isSelected
                            ? Theme.HUD.cool.opacity(0.12)
                            : Color.white.opacity(isHovered ? 0.05 : 0)
                    )
            )
            .overlay(
                RoundedRectangle(cornerRadius: Theme.HUD.Radius.control, style: .continuous)
                    .strokeBorder(isSelected ? Theme.HUD.cool.opacity(0.35) : .clear, lineWidth: 1)
            )
            .overlay(alignment: .leading) {
                if isSelected {
                    Capsule()
                        .fill(Theme.HUD.cool)
                        .frame(width: 3, height: 18)
                        .shadow(color: Theme.HUD.cool, radius: 4)
                        .offset(x: -12)
                }
            }
            .contentShape(RoundedRectangle(cornerRadius: Theme.HUD.Radius.control, style: .continuous))
        }
        .buttonStyle(.plain)
        .onHover { hovering in
            withAnimation(Theme.Anim.easeOut) { isHovered = hovering }
        }
        .accessibilityLabel(tab.label)
        .accessibilityAddTraits(isSelected ? [.isButton, .isSelected] : .isButton)
    }
}
