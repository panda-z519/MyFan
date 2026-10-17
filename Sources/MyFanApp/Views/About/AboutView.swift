import SwiftUI

/// About window: app identity, version, update state, feature chips, links.
struct AboutView: View {
    @ObservedObject private var localization = LocalizationManager.shared
    @ObservedObject private var updateManager = UpdateManager.shared

    private var version: String {
        Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String ?? "—"
    }

    private var build: String {
        Bundle.main.object(forInfoDictionaryKey: "CFBundleVersion") as? String ?? "—"
    }

    private var year: String {
        String(Calendar.current.component(.year, from: Date()))
    }

    static let contentWidth: CGFloat = 460

    var body: some View {
        VStack(alignment: .leading, spacing: 16) {
            heroCard
            sectionLabel("about.section.features")
            featureTiles
            sectionLabel("about.section.links")
            linksSection
            footerSection
        }
        .padding(.horizontal, 22)
        .padding(.top, 40)
        .padding(.bottom, 18)
        .frame(width: Self.contentWidth)
        .fixedSize(horizontal: false, vertical: true)
        .foregroundStyle(Theme.HUD.textPrimary)
        .background(HUDPanelBackground(glow: Theme.HUD.violet))
        .environment(\.colorScheme, .dark)
        .ignoresSafeArea()
        .tint(Theme.accent)
        .id(localization.language)
    }

    /// 顶部身份卡：图标、名称、版本读数、更新状态与一句话介绍。
    private var heroCard: some View {
        VStack(alignment: .leading, spacing: 14) {
            HStack(alignment: .center, spacing: 16) {
                HUDBrandMark(size: 72)

                VStack(alignment: .leading, spacing: 7) {
                    Text("MyFan")
                        .font(.system(size: 26, weight: .bold))
                    Text("about.version".localized(version, build))
                        .font(.caption.monospaced())
                        .foregroundStyle(Theme.HUD.cyanLight)
                        .padding(.horizontal, 8)
                        .padding(.vertical, 3)
                        .background(Capsule().fill(Theme.HUD.insetFill))
                        .overlay(Capsule().strokeBorder(Theme.HUD.cardStroke, lineWidth: 1))
                    updateStatus
                }
                Spacer(minLength: 0)
            }

            Rectangle()
                .fill(Theme.HUD.cardStroke)
                .frame(height: 1)

            taglineSection
        }
        .padding(16)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(
            RoundedRectangle(cornerRadius: 16, style: .continuous)
                .fill(
                    LinearGradient(
                        colors: [Theme.HUD.violet.opacity(0.16), Theme.HUD.cool.opacity(0.06)],
                        startPoint: .topLeading,
                        endPoint: .bottomTrailing
                    )
                )
        )
        .hudCard(radius: 16)
    }

    /// Update capsule mirroring `UpdateManager.phase`, plus a manual
    /// "check for updates" affordance when nothing is pending.
    @ViewBuilder
    private var updateStatus: some View {
        switch updateManager.phase {
        case .idle:
            checkForUpdatesButton

        case .available(let version):
            VStack(spacing: 5) {
                Button {
                    updateManager.installPendingUpdate()
                } label: {
                    updateCapsule(
                        icon: .download,
                        text: "about.update_install".localized(version)
                    )
                }
                .buttonStyle(.plain)

                if updateManager.releasePageURL != nil {
                    Button {
                        updateManager.openReleasePage()
                    } label: {
                        Text("about.update_release_notes".localized)
                            .font(.caption2)
                            .foregroundStyle(Theme.HUD.textSecondary)
                            .underline()
                    }
                    .buttonStyle(.plain)
                }
            }

        case .downloading(let fraction):
            updateProgressCapsule(
                text: "about.update_downloading".localized
                    + (fraction.map { " " + "update.card.percent".localized(Int($0 * 100)) } ?? ""))

        case .readyToInstall(let version):
            VStack(spacing: 5) {
                Button {
                    updateManager.installNow()
                } label: {
                    updateCapsule(
                        icon: .checkCircle,
                        text: version.isEmpty
                            ? "about.update_install_now.unknown".localized
                            : "about.update_install_now".localized(version)
                    )
                }
                .buttonStyle(.plain)

                Button {
                    updateManager.installLater()
                } label: {
                    Text("about.update_later".localized)
                        .font(.caption2)
                        .foregroundStyle(Theme.HUD.textSecondary)
                        .underline()
                }
                .buttonStyle(.plain)
            }

        case .installing:
            updateProgressCapsule(text: "about.update_installing".localized)

        case .failed:
            Button {
                updateManager.retryPendingUpdate()
            } label: {
                updateCapsule(
                    icon: .warning,
                    text: "about.update_retry".localized
                )
            }
            .buttonStyle(.plain)
        }
    }

    @ViewBuilder
    private var checkForUpdatesButton: some View {
        switch updateManager.manualCheckStatus {
        case .checking:
            HStack(spacing: 5) {
                ProgressView()
                    .controlSize(.mini)
                Text("about.update_check".localized)
                    .font(.caption2)
                    .foregroundStyle(Theme.HUD.textSecondary)
            }
        case .upToDate:
            HStack(spacing: 4) {
                MyFanIcon(.checkCircle, size: 11)
                Text("about.update_up_to_date".localized)
                    .font(.caption2.weight(.medium))
            }
            .foregroundStyle(Theme.HUD.green)
        case .idle:
            Button {
                updateManager.checkForUpdatesManually()
            } label: {
                Text("about.update_check".localized)
                    .font(.caption2)
                    .foregroundStyle(Theme.HUD.textSecondary)
                    .underline()
            }
            .buttonStyle(.plain)
        }
    }

    private func updateCapsule(icon: MyFanGlyph, text: String) -> some View {
        HStack(spacing: 5) {
            MyFanIcon(icon, size: 11)

            Text(text)
                .font(.caption2.weight(.medium))
        }
        .padding(.horizontal, 10)
        .padding(.vertical, 5)
        .background(Capsule().fill(Theme.HUD.cool.opacity(0.12)))
        .overlay(Capsule().strokeBorder(Theme.HUD.cool.opacity(0.4), lineWidth: 1))
        .foregroundStyle(Theme.HUD.cool)
        .shadow(color: Theme.HUD.cool.opacity(0.3), radius: 5)
        .contentShape(Capsule())
    }

    private func updateProgressCapsule(text: String) -> some View {
        HStack(spacing: 6) {
            ProgressView()
                .controlSize(.mini)

            Text(text)
                .font(.caption2.weight(.medium).monospacedDigit())
        }
        .padding(.horizontal, 10)
        .padding(.vertical, 5)
        .background(Capsule().fill(Theme.HUD.cool.opacity(0.12)))
        .overlay(Capsule().strokeBorder(Theme.HUD.cool.opacity(0.4), lineWidth: 1))
        .foregroundStyle(Theme.HUD.cool)
    }

    private var taglineSection: some View {
        Text("about.tagline".localized)
            .font(.callout)
            .foregroundStyle(Theme.HUD.textSecondary)
            .fixedSize(horizontal: false, vertical: true)
    }

    private func sectionLabel(_ key: String) -> some View {
        Text(key.localized.uppercased())
            .font(.caption2.weight(.semibold))
            .tracking(1.2)
            .foregroundStyle(Theme.HUD.textTertiary)
            .padding(.leading, 4)
            .padding(.bottom, -6)
    }

    private var featureTiles: some View {
        HStack(spacing: 10) {
            featureTile(icon: .fan, label: "about.chip.fans".localized, tint: Theme.HUD.cool)
            featureTile(icon: .temperature, label: "about.chip.temperature".localized, tint: Theme.HUD.warm)
            featureTile(icon: .chart, label: "about.chip.modules".localized, tint: Theme.HUD.violetLight)
        }
    }

    private var linksSection: some View {
        HStack(spacing: 10) {
            linkButton(icon: .link, label: "GitHub", url: "https://github.com/panda-z519/MyFan")
            linkButton(
                icon: .bug,
                label: "about.link.report_issue".localized,
                url: "https://github.com/panda-z519/MyFan/issues"
            )
        }
    }

    private var footerSection: some View {
        VStack(spacing: 3) {
            Text("about.footer.credit".localized)
                .font(.caption)
            Text("© \(year) panda-z519")
                .font(.caption2)
        }
        .foregroundStyle(Theme.HUD.textTertiary)
        .frame(maxWidth: .infinity)
        .padding(.top, 4)
    }

    private func featureTile(icon: MyFanGlyph, label: String, tint: Color) -> some View {
        VStack(alignment: .leading, spacing: 10) {
            MyFanIcon(icon, size: 18)
                .foregroundStyle(tint)
                .frame(width: 32, height: 32)
                .background(
                    RoundedRectangle(cornerRadius: 9, style: .continuous)
                        .fill(tint.opacity(0.13))
                )
                .shadow(color: tint.opacity(0.35), radius: 6)
            Text(label)
                .font(.callout.weight(.medium))
                .lineLimit(1)
                .minimumScaleFactor(0.8)
            Capsule()
                .fill(tint)
                .frame(width: 22, height: 3)
                .shadow(color: tint.opacity(0.6), radius: 3)
        }
        .padding(12)
        .frame(maxWidth: .infinity, alignment: .leading)
        .hudCard()
    }

    private func linkButton(icon: MyFanGlyph, label: String, url: String) -> some View {
        Button {
            if let target = URL(string: url) {
                NSWorkspace.shared.open(target)
            }
        } label: {
            Label(label, glyph: icon, size: 14)
                .font(.callout.weight(.medium))
                .frame(maxWidth: .infinity)
        }
        .buttonStyle(HUDButtonStyle())
    }
}
