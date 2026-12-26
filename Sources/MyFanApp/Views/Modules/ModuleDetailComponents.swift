import AppKit
import SwiftUI

/// Shared building blocks for the CPU/RAM/network detail popovers.

/// Tinted circle with a symbol (or a small spinner while busy), shared by the
/// popover header, module detail headers, and the helper status card.
struct TintedIconCircle: View {
    let icon: MyFanGlyph
    let tint: Color
    let size: CGFloat
    let iconSize: CGFloat
    var isBusy = false

    var body: some View {
        ZStack {
            Circle()
                .fill(tint.opacity(0.15))
            if isBusy {
                ProgressView()
                    .controlSize(.small)
            } else {
                MyFanIcon(icon, size: iconSize * 1.2)
                    .foregroundStyle(tint)
            }
        }
        .frame(width: size, height: size)
    }
}

struct ModuleDetailHeader<Trailing: View>: View {
    let icon: MyFanGlyph
    let title: String
    let tint: Color
    @ViewBuilder let trailing: () -> Trailing

    var body: some View {
        HStack(spacing: 10) {
            MyFanIcon(icon, size: 17)
                .foregroundStyle(Color.black.opacity(0.8))
                .frame(width: 30, height: 30)
                .background(
                    RoundedRectangle(cornerRadius: 9, style: .continuous)
                        .fill(LinearGradient(colors: [tint, tint.opacity(0.65)], startPoint: .topLeading, endPoint: .bottomTrailing))
                        .shadow(color: tint.opacity(0.45), radius: 8)
                )
                .accessibilityHidden(true)

            Text(title)
                .font(.headline)

            Spacer(minLength: 0)

            trailing()
        }
    }
}

struct ModuleCard<Content: View>: View {
    @ViewBuilder let content: () -> Content

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            content()
        }
        .padding(10)
        .frame(maxWidth: .infinity, alignment: .leading)
        .hudCard()
    }
}

/// The "top apps" card shared by the CPU and RAM popovers: caption header,
/// a measuring state until sampling lands, then rows plus show-more. An app
/// row with several processes expands in place into its per-process
/// breakdown; one app is open at a time.
struct TopAppsCard: View {
    let title: String
    let apps: [AppResourceUsage]
    var hasSampled = true
    let valueText: (any ResourceAmounts) -> String
    let fraction: (any ResourceAmounts) -> Double
    /// 按需读取已展开应用的子进程列表；未传时回退使用 `usage.processes`。
    var breakdownForApp: ((String) -> [ProcessUsage])?
    let tint: Color
    @Binding var isExpanded: Bool

    @State private var expandedAppID: String?

    var body: some View {
        ModuleCard {
            Text(title)
                .font(.caption.weight(.semibold))
                .foregroundStyle(Theme.HUD.textSecondary)
            if hasSampled, !apps.isEmpty {
                ForEach(apps.prefix(rowLimit)) { usage in
                    let expandable = usage.canExpand || !usage.processes.isEmpty
                    let resolvedProcesses =
                        expandedAppID == usage.id && expandable
                        ? (breakdownForApp?(usage.id) ?? usage.processes)
                        : []
                    let showsBreakdown = !resolvedProcesses.isEmpty
                    VStack(alignment: .leading, spacing: 6) {
                        AppUsageRow(
                            usage: usage,
                            valueText: valueText(usage),
                            fraction: fraction(usage),
                            tint: tint,
                            isBreakdownShown: showsBreakdown,
                            toggleBreakdown: expandable ? { toggle(usage.id) } : nil
                        )
                        if showsBreakdown {
                            ProcessBreakdownList(
                                processes: resolvedProcesses,
                                valueText: valueText,
                                fraction: fraction,
                                tint: tint
                            )
                            .transition(.opacity)
                        }
                    }
                }
                if apps.count > ProcessStatsMonitor.collapsedCount {
                    ShowMoreButton(isExpanded: $isExpanded)
                }
            } else {
                HStack(spacing: 8) {
                    ProgressView()
                        .controlSize(.small)
                    Text("module.apps.collecting".localized)
                        .font(.caption)
                        .foregroundStyle(Theme.HUD.textSecondary)
                }
                .frame(maxWidth: .infinity, alignment: .center)
                .padding(.vertical, 8)
            }
        }
        .animation(Theme.Anim.content, value: apps.map(\.id))
        .animation(Theme.Anim.content, value: isExpanded)
    }

    private func toggle(_ id: String) {
        withAnimation(Theme.Anim.content) {
            expandedAppID = expandedAppID == id ? nil : id
        }
    }

    private var rowLimit: Int {
        isExpanded ? ProcessStatsMonitor.expandedCount : ProcessStatsMonitor.collapsedCount
    }
}

struct ModuleInfoRow: View {
    let label: String
    let value: String
    var isCopyable = false

    var body: some View {
        HStack(spacing: 8) {
            Text(label)
                .foregroundStyle(Theme.HUD.textSecondary)
            Spacer(minLength: 12)
            Text(value)
                .monospacedDigit()
                .lineLimit(1)
                .truncationMode(.middle)
                .contentTransition(.numericText())
            if isCopyable, !value.isEmpty {
                CopyIconButton(value: value)
            }
        }
        .font(.callout)
    }
}

/// Small copy-to-pasteboard button that flashes a green checkmark.
struct CopyIconButton: View {
    let value: String

    @State private var justCopied = false
    @State private var resetTask: Task<Void, Never>?

    var body: some View {
        Button {
            NSPasteboard.general.clearContents()
            NSPasteboard.general.setString(value, forType: .string)
            withAnimation(Theme.Anim.easeOut) {
                justCopied = true
            }
            resetTask?.cancel()
            resetTask = Task { @MainActor in
                try? await Task.sleep(for: .seconds(1.4))
                guard !Task.isCancelled else { return }
                withAnimation(Theme.Anim.easeOut) {
                    justCopied = false
                }
            }
        } label: {
            MyFanIcon(justCopied ? .check : .copy, size: 12)
                .foregroundStyle(justCopied ? Theme.HUD.green : Theme.HUD.textSecondary)
        }
        .buttonStyle(.plain)
        .help("module.copy".localized)
        .accessibilityLabel("module.copy".localized)
    }
}

/// One app row inside the "top apps" list: icon, name, animated usage bar,
/// and the formatted value.
struct AppUsageRow: View {
    let usage: AppResourceUsage
    let valueText: String
    let fraction: Double
    let tint: Color
    var isBreakdownShown = false
    /// nil when the row is a single process with nothing to expand.
    var toggleBreakdown: (() -> Void)?

    var body: some View {
        if let toggleBreakdown {
            Button(action: toggleBreakdown) {
                content
                    .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .accessibilityElement(children: .ignore)
            .accessibilityLabel("\(usage.name), \(valueText)")
            .accessibilityValue(
                isBreakdownShown ? "module.apps.expanded".localized : "module.apps.collapsed".localized
            )
            .accessibilityHint("module.apps.breakdown_hint".localized)
            .accessibilityAddTraits(.isButton)
            .help("module.apps.breakdown_hint".localized)
        } else {
            content
        }
    }

    private var content: some View {
        HStack(spacing: 8) {
            if let icon = usage.icon {
                Image(nsImage: icon)
                    .resizable()
                    .frame(width: 18, height: 18)
            } else {
                ProcessPlaceholderIcon()
            }

            VStack(alignment: .leading, spacing: 2) {
                HStack {
                    Text(usage.name)
                        .font(.caption)
                        .lineLimit(1)
                        .truncationMode(.tail)
                    Spacer(minLength: 8)
                    // No numericText morph: the CPU list reorders almost every
                    // sample, and each morph is drawn on the CPU (glyph bitmaps
                    // via CGDrawingLayer) — it held the CPU popover near 26%.
                    Text(valueText)
                        .font(.caption.weight(.medium))
                        .monospacedDigit()
                        .foregroundStyle(Theme.HUD.textSecondary)
                    if toggleBreakdown != nil {
                        MyFanIcon(.chevronDown, size: 9)
                            .foregroundStyle(isBreakdownShown ? tint : Theme.HUD.textTertiary)
                            .rotationEffect(.degrees(isBreakdownShown ? 180 : 0))
                            .accessibilityHidden(true)
                    }
                }
                UsageBar(fraction: fraction, tint: tint)
            }
        }
    }
}

/// An expanded app's processes: indented under the app icon, smaller type,
/// a hairline guide on the left, and thin bars on the list's shared scale.
private struct ProcessBreakdownList: View {
    let processes: [ProcessUsage]
    let valueText: (any ResourceAmounts) -> String
    let fraction: (any ResourceAmounts) -> Double
    let tint: Color

    var body: some View {
        VStack(alignment: .leading, spacing: 5) {
            ForEach(processes) { process in
                VStack(alignment: .leading, spacing: 2) {
                    HStack(spacing: 6) {
                        Text(process.name)
                            .foregroundStyle(process.isOthers ? Theme.HUD.textTertiary : Theme.HUD.textPrimary.opacity(0.85))
                            .lineLimit(1)
                            .truncationMode(.middle)
                        if let pid = process.pid {
                            Text(verbatim: "\(pid)")
                                .foregroundStyle(Theme.HUD.textTertiary)
                                .monospacedDigit()
                        }
                        Spacer(minLength: 8)
                        Text(valueText(process))
                            .monospacedDigit()
                            .foregroundStyle(Theme.HUD.textSecondary)
                    }
                    .font(.caption2)
                    Capsule(style: .continuous)
                        .fill(Theme.HUD.track)
                        .frame(height: 2)
                        .overlay(alignment: .leading) {
                            GeometryReader { proxy in
                                Capsule(style: .continuous)
                                    .fill(tint.opacity(0.75))
                                    .frame(width: max(2, proxy.size.width * min(1, max(0, fraction(process)))))
                            }
                        }
                }
                .accessibilityElement(children: .combine)
            }
        }
        // Per-sample updates (values, CPU reordering) apply in one step: the
        // card's reorder spring would otherwise re-animate every breakdown
        // row each tick. Opening and closing still animate via the
        // transition at the call site.
        .transaction { $0.animation = nil }
        .padding(.leading, 10)
        .overlay(alignment: .leading) {
            Rectangle()
                .fill(Theme.HUD.cardStroke)
                .frame(width: 1)
        }
        // Lines up the breakdown with the app name, past the 18 pt icon.
        .padding(.leading, 16)
    }
}

/// Uniform stand-in for processes without an app bundle (daemons, compilers,
/// command-line tools): a light tile that stays legible on the dark HUD.
private struct ProcessPlaceholderIcon: View {
    var body: some View {
        RoundedRectangle(cornerRadius: 4.5, style: .continuous)
            .fill(Color.white.opacity(0.14))
            .overlay(
                RoundedRectangle(cornerRadius: 4.5, style: .continuous)
                    .strokeBorder(Color.white.opacity(0.22), lineWidth: 0.5)
            )
            .overlay(
                MyFanIcon(.terminal, size: 12)
                    .foregroundStyle(Theme.HUD.textPrimary.opacity(0.85))
            )
            .frame(width: 18, height: 18)
            .accessibilityHidden(true)
    }
}

struct UsageBar: View {
    let fraction: Double
    let tint: Color

    var body: some View {
        GeometryReader { proxy in
            ZStack(alignment: .leading) {
                Capsule(style: .continuous)
                    .fill(Theme.HUD.track)
                Capsule(style: .continuous)
                    .fill(LinearGradient(colors: [tint.opacity(0.7), tint], startPoint: .leading, endPoint: .trailing))
                    .frame(width: max(3, proxy.size.width * min(1, max(0, fraction))))
                    .shadow(color: tint.opacity(0.4), radius: 3)
            }
        }
        .frame(height: 4)
        .animation(Theme.Anim.content, value: fraction)
    }
}

/// Expands the top-processes list from the compact five to the full set the
/// monitor keeps; the popover grows with the content.
struct ShowMoreButton: View {
    @Binding var isExpanded: Bool

    var body: some View {
        Button {
            isExpanded.toggle()
        } label: {
            HStack(spacing: 4) {
                Text(isExpanded ? "module.apps.show_less".localized : "module.apps.show_more".localized)
                MyFanIcon(isExpanded ? .chevronUp : .chevronDown, size: 10)
            }
            .font(.caption.weight(.medium))
            .foregroundStyle(Theme.HUD.textSecondary)
            .frame(maxWidth: .infinity)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .padding(.top, 2)
    }
}

/// Big current value shown at the right of a module header.
struct ModuleHeaderValue: View {
    let text: String

    var body: some View {
        Text(text)
            .font(.system(size: 24, weight: .bold, design: .monospaced))
            .contentTransition(.numericText())
    }
}
