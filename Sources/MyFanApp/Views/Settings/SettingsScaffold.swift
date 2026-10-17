import SwiftUI

enum SettingsLayout {
    /// The window content size and the SwiftUI root frame share this one
    /// constant; the tab sidebar sits on the left, under the title bar.
    static let windowSize = CGSize(width: 1008, height: 640)
    static let sidebarWidth: CGFloat = 208
    static let topInset: CGFloat = 12
    static let leadingPadding: CGFloat = 20
    static let trailingPadding: CGFloat = 12
    static let trailingControlWidth: CGFloat = 220
    /// Every tab is pinned to this width so one tab's rigid rows can never
    /// widen the shared tab stack and eat the window margins.
    static let contentWidth: CGFloat = windowSize.width - sidebarWidth - leadingPadding - trailingPadding
}

struct SettingsTrailingControl<Content: View>: View {
    var width: CGFloat = SettingsLayout.trailingControlWidth
    @ViewBuilder let content: () -> Content

    var body: some View {
        HStack(spacing: 0) {
            Spacer(minLength: 0)
            content()
        }
        .frame(width: width, alignment: .trailing)
    }
}

struct SettingsPane<Content: View>: View {
    @ViewBuilder let content: () -> Content

    var body: some View {
        ScrollView {
            VStack(spacing: 14) {
                content()
            }
            .frame(maxWidth: .infinity, alignment: .top)
            .padding(.trailing, 8)
            .padding(.vertical, 2)
        }
    }
}

struct SettingsSurface<Content: View>: View {
    let icon: MyFanGlyph
    let title: String
    @ViewBuilder let content: () -> Content

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            HStack(spacing: 9) {
                MyFanIcon(icon, size: 15)
                    .foregroundStyle(Color.black.opacity(0.8))
                    .frame(width: 26, height: 26)
                    .background(
                        RoundedRectangle(cornerRadius: 8, style: .continuous)
                            .fill(
                                LinearGradient(
                                    colors: [Theme.HUD.cool, Theme.HUD.violet],
                                    startPoint: .topLeading,
                                    endPoint: .bottomTrailing
                                )
                            )
                            .shadow(color: Theme.HUD.cool.opacity(0.35), radius: 6)
                    )
                    .accessibilityHidden(true)

                Text(title)
                    .font(.system(size: 14, weight: .semibold))
            }

            content()
        }
        .padding(16)
        .frame(maxWidth: .infinity, alignment: .leading)
        .hudCard(radius: 16)
    }
}

struct SettingsRow<Content: View>: View {
    let title: String
    var subtitle: String?
    var icon: MyFanGlyph?
    /// Narrow panes (next to the Display sidebar) pass a smaller width for
    /// compact controls like toggles, so the text column keeps the room
    /// instead of a mostly-empty reserved column.
    var trailingWidth: CGFloat = SettingsLayout.trailingControlWidth
    @ViewBuilder let content: () -> Content

    var body: some View {
        HStack(spacing: 12) {
            if let icon {
                MyFanIcon(icon, size: 17)
                    .foregroundStyle(Theme.accent)
                    .frame(width: 22, alignment: .center)
            }

            VStack(alignment: .leading, spacing: 2) {
                Text(title)
                    .font(.callout.weight(.semibold))
                if let subtitle {
                    Text(subtitle)
                        .font(.caption)
                        .foregroundStyle(Theme.HUD.textSecondary)
                        .fixedSize(horizontal: false, vertical: true)
                }
            }

            Spacer(minLength: 24)
            SettingsTrailingControl(width: trailingWidth) {
                content()
            }
        }
        .padding(.vertical, 2)
    }
}

/// The recurring settings row whose trailing control is a bare switch.
struct SettingsToggleRow: View {
    let title: String
    var subtitle: String?
    var icon: MyFanGlyph?
    var trailingWidth: CGFloat = SettingsLayout.trailingControlWidth
    @Binding var isOn: Bool
    var isDisabled = false

    var body: some View {
        SettingsRow(title: title, subtitle: subtitle, icon: icon, trailingWidth: trailingWidth) {
            Toggle("", isOn: $isOn)
                .labelsHidden()
                .toggleStyle(.switch)
                .disabled(isDisabled)
        }
    }
}

struct SettingsDivider: View {
    var body: some View {
        Rectangle()
            .fill(Theme.HUD.cardStroke)
            .frame(height: 1)
    }
}
