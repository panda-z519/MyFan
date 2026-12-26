import MyFanCore
import SwiftUI

struct MemoryModuleDetailView: View {
    @ObservedObject var stats: SystemStatsMonitor
    @ObservedObject var processes: ProcessStatsMonitor
    @ObservedObject var settings: AppSettingsStore
    let tickSeconds: Double
    var animated = true

    @State private var isExpanded = false

    /// Same resolution as the menu bar label, so the popover chart always
    /// matches the colors the user configured for the module.
    private var tint: Color {
        ModuleColorResolver.memoryChartColor(
            percent: stats.snapshot.memoryPercent,
            settings: settings,
            adaptsToWindowBackground: true
        )
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            ModuleDetailHeader(icon: .memory, title: "system.memory".localized, tint: tint) {
                VStack(alignment: .trailing, spacing: 0) {
                    ModuleHeaderValue(text: stats.snapshot.memoryPercent.map { AppFormatters.percent($0) } ?? "--%")
                    Text(
                        "module.memory.of_total".localized(
                            AppFormatters.memoryGigabytes(stats.snapshot.memoryUsedBytes),
                            AppFormatters.memoryGigabytes(stats.snapshot.memoryTotalBytes)
                        )
                    )
                    .font(.caption2)
                    .monospacedDigit()
                    .foregroundStyle(Theme.HUD.textSecondary)
                }
            }

            SparklineChart(
                values: stats.memoryHistory,
                capacity: SystemStatsMonitor.historyCapacity,
                peak: 100,
                color: tint,
                tickSeconds: tickSeconds,
                animated: animated,
                adaptsToWindowBackground: true
            )
            .frame(height: 64)
            .clipShape(RoundedRectangle(cornerRadius: 6, style: .continuous))
            .padding(6)
            .hudInset(radius: 10)

            ModuleCard {
                ModuleInfoRow(
                    label: "module.memory.used".localized,
                    value: AppFormatters.memoryGigabytes(stats.snapshot.memoryUsedBytes)
                )
                if let breakdown = stats.snapshot.memoryBreakdown {
                    // Activity Monitor's rows; the three "used" parts add up
                    // to the figure above (each row rounds to 0.1 GB on its own).
                    MemoryBreakdownRow(
                        label: "module.memory.app".localized,
                        bytes: breakdown.appBytes
                    )
                    MemoryBreakdownRow(
                        label: "module.memory.wired".localized,
                        bytes: breakdown.wiredBytes
                    )
                    MemoryBreakdownRow(
                        label: "module.memory.compressed".localized,
                        bytes: breakdown.compressedBytes
                    )
                    ModuleInfoRow(
                        label: "module.memory.cached_files".localized,
                        value: AppFormatters.memoryGigabytes(breakdown.cachedFilesBytes)
                    )
                }
                ModuleInfoRow(
                    label: "module.memory.free".localized,
                    value: AppFormatters.memoryGigabytes(availableBytes)
                )
                if let swapUsed = stats.snapshot.swapUsedBytes {
                    ModuleInfoRow(
                        label: "module.memory.swap_used".localized,
                        value: AppFormatters.memoryAmount(swapUsed)
                    )
                }
                HStack(spacing: 8) {
                    Text("module.memory.pressure".localized)
                        .foregroundStyle(Theme.HUD.textSecondary)
                    Spacer(minLength: 12)
                    PressureBadge(band: pressureBand)
                }
                .font(.callout)
            }

            TopAppsCard(
                title: "module.apps.memory".localized,
                apps: processes.topMemoryApps,
                valueText: { AppFormatters.memoryGigabytes($0.memoryBytes) },
                fraction: { Double($0.memoryBytes) / barScale },
                breakdownForApp: { processes.breakdown(for: $0, metric: .memory) },
                tint: tint,
                isExpanded: $isExpanded
            )
        }
        .padding(14)
        .frame(width: 300)
        .foregroundStyle(Theme.HUD.textPrimary)
        .background(HUDPanelBackground(glow: tint))
        .environment(\.colorScheme, .dark)
        .onAppear {
            stats.setMemoryDetailOpen(true)
            processes.start()
        }
        .onDisappear {
            stats.setMemoryDetailOpen(false)
            processes.stop()
        }
    }

    private var availableBytes: UInt64? {
        guard let used = stats.snapshot.memoryUsedBytes else { return nil }
        let total = stats.snapshot.memoryTotalBytes
        return total > used ? total - used : 0
    }

    private var barScale: Double {
        Double(max(processes.topMemoryApps.first?.memoryBytes ?? 1, 1))
    }

    private var pressureBand: MemoryPressureLevel {
        SystemLoadRules.memoryPressureLevel(
            sysctlLevel: stats.snapshot.memoryPressureSysctlLevel,
            usedPercent: stats.snapshot.memoryPercent
        )
    }
}

extension MemoryPressureLevel {
    var label: String {
        switch self {
        case .normal:
            return "module.memory.pressure.normal".localized
        case .elevated:
            return "module.memory.pressure.elevated".localized
        case .high:
            return "module.memory.pressure.high".localized
        }
    }

    var tint: Color {
        switch self {
        case .normal:
            return .green
        case .elevated:
            return .orange
        case .high:
            return .red
        }
    }
}

private struct MemoryBreakdownRow: View {
    let label: String
    let bytes: UInt64

    var body: some View {
        HStack(spacing: 8) {
            Text(label)
                .foregroundStyle(Theme.HUD.textSecondary)
                .padding(.leading, 12)
            Spacer(minLength: 12)
            Text(AppFormatters.memoryGigabytes(bytes))
                .monospacedDigit()
                .lineLimit(1)
                .foregroundStyle(Theme.HUD.textSecondary)
        }
        .font(.caption)
    }
}

private struct PressureBadge: View {
    let band: MemoryPressureLevel

    var body: some View {
        HStack(spacing: 5) {
            Circle()
                .fill(band.tint)
                .frame(width: 7, height: 7)
            Text(band.label)
                .font(.callout.weight(.medium))
        }
        .padding(.horizontal, 8)
        .padding(.vertical, 2)
        .background(
            Capsule(style: .continuous)
                .fill(band.tint.opacity(0.12))
        )
        .animation(Theme.Anim.easeOut, value: band.label)
    }
}
