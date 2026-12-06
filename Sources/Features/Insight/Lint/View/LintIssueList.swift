//
//  LintIssueList.swift
//  ZhiYu
//
//  Created by Antigravity on 2026/05/23.
//  Copyright © 2026 WangChong. All rights reserved.
//
//  系统层级：[L3] 表现层
//  核心职责：知识健康检查面板 — 健康得分仪表盘 / 指标网格 / 问题分组列表。
//

import SwiftUI
import UFPCore
import UFPDesignSystem

// MARK: - 健康检查板块

// 进度环描边宽度（组件特定值）
private let progressRingLineWidth: CGFloat = 10

// 健康检查业务阈值常量
private enum InsightBusinessConstants {
    /// 健康分"差"档上限阈值
    static let healthPoorThreshold = 50
    static let excellentRangeLabel = "90-100"
    static let goodRangeLabel = "70-89"
    static let fairRangeLabel = "50-69"
}

private struct HealthRangeLegendItem: Identifiable {
    let label: String
    let range: String
    let color: Color
    var id: String { range }
}

/// 知识治理健康检查总面板：包含仪表盘头部、指标网格与问题分组列表
struct LintHealthCheckSection: View {
    @Environment(AppStore.self) var store
    @Environment(\.interfaceIdiom) private var idiom
    let aiStore: AIWorkflowStore
    let healthColor: Color
    let onRun: () -> Void

    var formattedLastDate: String {
        if let date = aiStore.lastLintDate {
            return date.formatted(as: Date.AppFormatStyle.slashDetailed)
        }
        return L10n.Lint.lastCheckNever
    }

    var body: some View {
        ScrollView {
            VStack(spacing: DesignTokens.Spacing.standardPadding) {
                // 1. Dashboard Header
                healthDashboardHeader

                // 2. Metrics Grid
                metricsGrid

                // 3. Issue List (如果存在问题)
                if !aiStore.lintIssues.isEmpty {
                    VStack(alignment: .leading, spacing: DesignTokens.Spacing.medium) {
                        Text(L10n.Lint.detailIssues)
                            .font(.headline)

                        VStack(alignment: .leading, spacing: 0) {
                            issueSection(title: L10n.Lint.errors(aiStore.lintIssues.filter { $0.severity == .error }.count),
                                         issues: aiStore.lintIssues.filter { $0.severity == .error },
                                         icon: DesignTokens.Icons.errorCircle, color: .red)

                            issueSection(title: L10n.Lint.warnings(aiStore.lintIssues.filter { $0.severity == .warning }.count),
                                         issues: aiStore.lintIssues.filter { $0.severity == .warning },
                                         icon: DesignTokens.Icons.warning, color: .orange)

                            issueSection(title: L10n.Lint.tips(aiStore.lintIssues.filter { $0.severity == .info }.count),
                                         issues: aiStore.lintIssues.filter { $0.severity == .info },
                                         icon: DesignTokens.Icons.info, color: .blue)
                        }
                        .appContainer(padding: true)
                    }
                }
            }
            .padding(DesignTokens.Spacing.standardPadding)
        }
    }

    // MARK: - Dashboard 头部

    private var healthDashboardHeader: some View {
        VStack(alignment: .leading, spacing: DesignTokens.Spacing.standardPadding) {
            // 顶部元数据行：上次检查时间
            HStack(spacing: DesignTokens.Spacing.small) {
                Label(L10n.Lint.lastCheckTitle, systemImage: DesignTokens.Icons.clock)
                    .font(.caption.weight(.semibold))
                    .foregroundStyle(.appSecondary)
                Spacer()
                Text(formattedLastDate)
                    .font(.caption.monospacedDigit())
                    .foregroundStyle(.appText)
                    .padding(.horizontal, DesignTokens.Spacing.small)
                    .padding(.vertical, DesignTokens.Spacing.atomic)
                    .background(Color.appBackground.opacity(DesignTokens.Opacity.medium))
                    .clipShape(Capsule())
            }

            Divider()
                .opacity(DesignTokens.Opacity.subtle)

            // 主体区域：左侧健康得分环 + 右侧分档图例（自然并排，避免重叠挤压）
            HStack(alignment: .center, spacing: DesignTokens.Spacing.wide) {
                ZStack {
                    Circle()
                        .stroke(healthColor.opacity(DesignTokens.Opacity.light), lineWidth: progressRingLineWidth)
                        .frame(width: DesignTokens.Spacing.Lint.chartSize, height: DesignTokens.Spacing.Lint.chartSize)

                    Circle()
                        .trim(from: 0, to: CGFloat(aiStore.lintScore) / FeatureConstants.LintHealthThreshold.progressMax)
                        .stroke(
                            LinearGradient(colors: [healthColor.opacity(DesignTokens.Opacity.dim), healthColor], startPoint: .top, endPoint: .bottom),
                            style: StrokeStyle(lineWidth: progressRingLineWidth, lineCap: .round)
                        )
                        .frame(width: DesignTokens.Spacing.Lint.chartSize, height: DesignTokens.Spacing.Lint.chartSize)
                        .rotationEffect(.degrees(-90))

                    VStack(spacing: DesignTokens.Spacing.atomic) {
                        Text("\(aiStore.lintScore)")
                            .font(.system(size: DesignTokens.Spacing.Lint.scoreFontSize, weight: .bold, design: .rounded))
                            .monospacedDigit()
                            .foregroundStyle(.appText)

                        Text(aiStore.healthLevel.title)
                            .font(.system(size: DesignTokens.Typography.subheadlineFontSize, weight: .bold))
                            .foregroundStyle(healthColor)
                    }
                }
                .padding(.vertical, DesignTokens.Spacing.tiny)

                Spacer(minLength: DesignTokens.Spacing.small)

                VStack(alignment: .leading, spacing: DesignTokens.Spacing.small) {
                    let ranges = [
                        HealthRangeLegendItem(label: L10n.Lint.healthExcellent, range: InsightBusinessConstants.excellentRangeLabel, color: Color.theme.green),
                        HealthRangeLegendItem(label: L10n.Lint.healthGood, range: InsightBusinessConstants.goodRangeLabel, color: .appAccent),
                        HealthRangeLegendItem(label: L10n.Lint.healthFair, range: InsightBusinessConstants.fairRangeLabel, color: Color.theme.orange),
                        HealthRangeLegendItem(label: L10n.Lint.healthPoor, range: "< \(InsightBusinessConstants.healthPoorThreshold)", color: Color.theme.red)
                    ]

                    ForEach(ranges) { item in
                        HStack(spacing: DesignTokens.Spacing.small) {
                            Circle()
                                .fill(item.color)
                                .frame(
                                    width: FeatureConstants.WorkspaceV2.statusBarDotSize,
                                    height: FeatureConstants.WorkspaceV2.statusBarDotSize
                                )
                            Text(item.label)
                                .font(.caption.weight(.semibold))
                                .foregroundStyle(.appText)
                                .lineLimit(1)
                            Spacer(minLength: DesignTokens.Spacing.small)
                            Text(item.range)
                                .font(.caption.monospaced())
                                .foregroundStyle(.appSecondary)
                                .lineLimit(1)
                        }
                    }
                }
                .frame(maxWidth: .infinity, alignment: .leading)
            }
            .padding(.horizontal, DesignTokens.Spacing.small)
        }
        .padding(DesignTokens.Spacing.standardPadding)
        .appContainer(
            background: Color.appCard.opacity(DesignTokens.Opacity.prominent),
            cornerRadius: DesignTokens.Metrics.dashboardRadius,
            padding: false
        )
    }

    // MARK: - 指标网格

    private var metricsGrid: some View {
        let columns = Array(
            repeating: GridItem(.flexible(), spacing: DesignTokens.Spacing.medium),
            count: FeatureConstants.WorkspaceV2.lintMetricGridColumns
        )
        return LazyVGrid(columns: columns, spacing: DesignTokens.Spacing.medium) {
            InsightMetricCard(title: L10n.Lint.metricPages,
                              value: "\(store.pages.count)",
                              icon: DesignTokens.Icons.documentFill,
                              color: Color.theme.blue,
                              layout: .lint)

            InsightMetricCard(title: L10n.Lint.metricBroken,
                              value: "\(store.brokenLinkCount)",
                              icon: DesignTokens.Icons.link,
                              color: Color.theme.red,
                              layout: .lint)

            InsightMetricCard(title: L10n.Lint.metricOrphans,
                              value: "\(store.orphanPageCount)",
                              icon: DesignTokens.Icons.orphanPage,
                              color: Color.theme.orange,
                              layout: .lint)

            InsightMetricCard(title: L10n.Lint.metricLinks,
                              value: "\(store.totalConnectionCount)",
                              icon: DesignTokens.Icons.network,
                              color: .appAccent,
                              layout: .lint)
        }
    }

    // MARK: - 问题分组

    private func issueSection(title: String, issues: [LintIssue], icon: String, color: Color) -> some View {
        Group {
            if !issues.isEmpty {
                VStack(alignment: .leading, spacing: DesignTokens.Spacing.medium) {
                    HStack {
                        InsightSectionHeader(title: title, icon: icon, color: color)
                        Spacer()
                    }
                    .padding(.horizontal, DesignTokens.Spacing.tiny)

                    VStack(spacing: 0) {
                        ForEach(issues) { issue in
                            LintIssueRow(issue: issue)
                                .padding(.horizontal)
                                .padding(.vertical, DesignTokens.Spacing.small)

                            if issue.id != issues.last?.id {
                                Divider().padding(.leading, DesignTokens.ComponentSpacing.ultra)
                            }
                        }
                    }
                    .appContainer(padding: true)
                }
                .padding(.bottom, DesignTokens.Spacing.small)
            }
        }
    }
}

// MARK: - 宽画布 Bento 方案 A：顶部 Hero 总览卡 + 50/50 问题诊断卡

/// 桌面宽画布顶部全宽 Hero 总览卡：健康分环 + 状态摘要 + 双主 CTA + 4 列 KPI 横条
struct LintWideHeroOverviewCard: View {
    @Environment(AppStore.self) private var store
    let aiStore: AIWorkflowStore
    let healthColor: Color
    let isRunning: Bool
    let onRunLint: () -> Void
    let onRunAIScan: () -> Void

    private var formattedLastDate: String {
        if let date = aiStore.lastLintDate {
            return date.formatted(as: Date.AppFormatStyle.slashDetailed)
        }
        return L10n.Lint.lastCheckNever
    }

    var body: some View {
        VStack(alignment: .leading, spacing: DesignTokens.Spacing.standardPadding) {
            heroTopRow
            Divider().opacity(DesignTokens.Opacity.subtle)
            heroMetricsStrip
        }
        .padding(DesignTokens.Spacing.standardPadding)
        .appContainer(
            background: Color.appCard.opacity(DesignTokens.Opacity.prominent),
            cornerRadius: DesignTokens.Metrics.dashboardRadius,
            padding: false
        )
    }

    private var heroTopRow: some View {
        HStack(alignment: .center, spacing: DesignTokens.Spacing.wide) {
            scoreRingView

            VStack(alignment: .leading, spacing: DesignTokens.Spacing.small) {
                HStack(spacing: DesignTokens.Spacing.small) {
                    Text(L10n.Lint.title)
                        .font(.title2.weight(.bold))
                        .foregroundStyle(.appText)
                    Text(aiStore.healthLevel.title)
                        .font(.caption.weight(.bold))
                        .foregroundStyle(healthColor)
                        .padding(.horizontal, DesignTokens.Spacing.small)
                        .padding(.vertical, DesignTokens.Spacing.atomic)
                        .background(healthColor.opacity(DesignTokens.Opacity.subtle))
                        .clipShape(Capsule())
                }

                HStack(spacing: DesignTokens.Spacing.small) {
                    Label(L10n.Lint.lastCheckTitle, systemImage: DesignTokens.Icons.clock)
                        .font(.caption)
                        .foregroundStyle(.appSecondary)
                    Text(formattedLastDate)
                        .font(.caption.monospacedDigit())
                        .foregroundStyle(.appText)
                }

                compactRangeLegend
            }

            Spacer(minLength: DesignTokens.Spacing.medium)

            HStack(spacing: DesignTokens.Spacing.small) {
                heroActionButton(
                    title: isRunning ? L10n.Lint.scanning : L10n.Lint.runCheck,
                    icon: DesignTokens.Icons.healthCheck,
                    tint: Color.appAccent,
                    isLoading: isRunning,
                    action: onRunLint
                )
                heroActionButton(
                    title: aiStore.isScanningAI ? L10n.Lint.scanning : L10n.Lint.runAIScan,
                    icon: DesignTokens.Icons.sparkles,
                    tint: Color.theme.purple,
                    isLoading: aiStore.isScanningAI,
                    action: onRunAIScan
                )
            }
        }
    }

    private var scoreRingView: some View {
        ZStack {
            Circle()
                .stroke(healthColor.opacity(DesignTokens.Opacity.light), lineWidth: progressRingLineWidth)
                .frame(width: DesignTokens.Spacing.Lint.chartSize, height: DesignTokens.Spacing.Lint.chartSize)

            Circle()
                .trim(from: 0, to: CGFloat(aiStore.lintScore) / FeatureConstants.LintHealthThreshold.progressMax)
                .stroke(
                    LinearGradient(colors: [healthColor.opacity(DesignTokens.Opacity.dim), healthColor], startPoint: .top, endPoint: .bottom),
                    style: StrokeStyle(lineWidth: progressRingLineWidth, lineCap: .round)
                )
                .frame(width: DesignTokens.Spacing.Lint.chartSize, height: DesignTokens.Spacing.Lint.chartSize)
                .rotationEffect(.degrees(-90))

            VStack(spacing: DesignTokens.Spacing.atomic) {
                Text("\(aiStore.lintScore)")
                    .font(.system(size: DesignTokens.Spacing.Lint.scoreFontSize, weight: .bold, design: .rounded))
                    .monospacedDigit()
                    .foregroundStyle(.appText)
                Text(aiStore.healthLevel.title)
                    .font(.caption.weight(.bold))
                    .foregroundStyle(healthColor)
            }
        }
    }

    private var compactRangeLegend: some View {
        let ranges = [
            HealthRangeLegendItem(label: L10n.Lint.healthExcellent, range: InsightBusinessConstants.excellentRangeLabel, color: Color.theme.green),
            HealthRangeLegendItem(label: L10n.Lint.healthGood, range: InsightBusinessConstants.goodRangeLabel, color: .appAccent),
            HealthRangeLegendItem(label: L10n.Lint.healthFair, range: InsightBusinessConstants.fairRangeLabel, color: Color.theme.orange),
            HealthRangeLegendItem(label: L10n.Lint.healthPoor, range: "< \(InsightBusinessConstants.healthPoorThreshold)", color: Color.theme.red)
        ]
        return HStack(spacing: DesignTokens.Spacing.medium) {
            ForEach(ranges) { item in
                HStack(spacing: DesignTokens.Spacing.tiny) {
                    Circle()
                        .fill(item.color)
                        .frame(
                            width: FeatureConstants.WorkspaceV2.statusBarDotSize,
                            height: FeatureConstants.WorkspaceV2.statusBarDotSize
                        )
                    Text("\(item.label) \(item.range)")
                        .font(.caption2.monospacedDigit())
                        .foregroundStyle(.appSecondary)
                        .lineLimit(1)
                }
            }
        }
        .padding(.top, DesignTokens.Spacing.atomic)
    }

    private var heroMetricsStrip: some View {
        let columns = Array(
            repeating: GridItem(.flexible(), spacing: DesignTokens.Spacing.medium),
            count: FeatureConstants.WorkspaceV2.kpiGridColumns
        )
        return LazyVGrid(columns: columns, spacing: DesignTokens.Spacing.medium) {
            InsightMetricCard(title: L10n.Lint.metricPages, value: "\(store.pages.count)", icon: DesignTokens.Icons.documentFill, color: Color.theme.blue, layout: .lint)
            InsightMetricCard(title: L10n.Lint.metricBroken, value: "\(store.brokenLinkCount)", icon: DesignTokens.Icons.link, color: Color.theme.red, layout: .lint)
            InsightMetricCard(title: L10n.Lint.metricOrphans, value: "\(store.orphanPageCount)", icon: DesignTokens.Icons.orphanPage, color: Color.theme.orange, layout: .lint)
            InsightMetricCard(title: L10n.Lint.metricLinks, value: "\(store.totalConnectionCount)", icon: DesignTokens.Icons.network, color: .appAccent, layout: .lint)
        }
    }

    private func heroActionButton(
        title: String,
        icon: String,
        tint: Color,
        isLoading: Bool,
        action: @escaping () -> Void
    ) -> some View {
        Button {
            HapticFeedback.shared.trigger(.selection)
            action()
        } label: {
            HStack(spacing: DesignTokens.Spacing.small) {
                if isLoading {
                    ProgressView().controlSize(.small).tint(.white)
                } else {
                    Image(systemName: icon).font(.subheadline.weight(.semibold))
                }
                Text(title).font(.subheadline.weight(.semibold)).lineLimit(1)
            }
            .foregroundStyle(Color.theme.white)
            .padding(.horizontal, DesignTokens.Spacing.standardPadding)
            .padding(.vertical, DesignTokens.Spacing.small)
            .background(tint)
            .clipShape(Capsule())
            .contentShape(Capsule())
        }
        .buttonStyle(.plain)
        .disabled(isLoading)
    }
}

/// 宽画布左栏 50% Bento 卡：结构化问题诊断（0 问题时展示清晰体检通过状态）
struct LintIssuesBentoCard: View {
    @Environment(AppStore.self) private var store
    let aiStore: AIWorkflowStore
    let healthColor: Color

    var body: some View {
        VStack(alignment: .leading, spacing: DesignTokens.Spacing.standardPadding) {
            HStack {
                AppSectionHeader(
                    title: L10n.Lint.detailIssues,
                    icon: DesignTokens.Icons.healthCheck,
                    iconColor: healthColor
                )
                Spacer()
                Text("\(aiStore.lintIssues.count)")
                    .font(.caption.weight(.bold).monospacedDigit())
                    .foregroundStyle(aiStore.lintIssues.isEmpty ? Color.theme.green : Color.theme.orange)
                    .padding(.horizontal, DesignTokens.Spacing.small)
                    .padding(.vertical, DesignTokens.Spacing.atomic)
                    .background((aiStore.lintIssues.isEmpty ? Color.theme.green : Color.theme.orange).opacity(DesignTokens.Opacity.subtle))
                    .clipShape(Capsule())
            }

            Divider().opacity(DesignTokens.Opacity.subtle)

            if aiStore.lintIssues.isEmpty {
                healthyEmptyState
            } else {
                VStack(alignment: .leading, spacing: DesignTokens.Spacing.medium) {
                    bentoIssueGroup(
                        title: L10n.Lint.errors(aiStore.lintIssues.filter { $0.severity == .error }.count),
                        issues: aiStore.lintIssues.filter { $0.severity == .error },
                        icon: DesignTokens.Icons.errorCircle,
                        color: Color.theme.red
                    )
                    bentoIssueGroup(
                        title: L10n.Lint.warnings(aiStore.lintIssues.filter { $0.severity == .warning }.count),
                        issues: aiStore.lintIssues.filter { $0.severity == .warning },
                        icon: DesignTokens.Icons.warning,
                        color: Color.theme.orange
                    )
                    bentoIssueGroup(
                        title: L10n.Lint.tips(aiStore.lintIssues.filter { $0.severity == .info }.count),
                        issues: aiStore.lintIssues.filter { $0.severity == .info },
                        icon: DesignTokens.Icons.info,
                        color: Color.theme.blue
                    )
                }
            }
        }
        .padding(DesignTokens.Spacing.standardPadding)
        .frame(maxWidth: .infinity, minHeight: DesignTokens.Metrics.chartHeight, alignment: .topLeading)
        .appContainer(
            background: Color.appCard.opacity(DesignTokens.Opacity.dim),
            cornerRadius: DesignTokens.Metrics.dashboardRadius,
            padding: false
        )
    }

    private var healthyEmptyState: some View {
        VStack(spacing: DesignTokens.Spacing.medium) {
            ZStack {
                Circle()
                    .fill(Color.theme.green.opacity(DesignTokens.Opacity.subtle))
                    .frame(width: DesignTokens.IconSize.xxlarge, height: DesignTokens.IconSize.xxlarge)
                Image(systemName: DesignTokens.Icons.check)
                    .font(.title2.weight(.bold))
                    .foregroundStyle(Color.theme.green)
            }
            .padding(.top, DesignTokens.Spacing.medium)

            Text(L10n.Lint.noIssues)
                .font(.headline)
                .foregroundStyle(.appText)

            Text(L10n.Lint.noIssuesHint)
                .font(.subheadline)
                .foregroundStyle(.appSecondary)
                .multilineTextAlignment(.center)

            LazyVGrid(
                columns: Array(
                    repeating: GridItem(.flexible(), spacing: DesignTokens.Spacing.small),
                    count: FeatureConstants.WorkspaceV2.lintMetricGridColumns
                ),
                spacing: DesignTokens.Spacing.small
            ) {
                passedCheckChip(title: L10n.Lint.metricBroken, count: store.brokenLinkCount)
                passedCheckChip(title: L10n.Lint.metricOrphans, count: store.orphanPageCount)
                passedCheckChip(title: L10n.Lint.metricPages, count: store.pages.count)
                passedCheckChip(title: L10n.Lint.metricLinks, count: store.totalConnectionCount)
            }
            .padding(.top, DesignTokens.Spacing.small)
        }
        .frame(maxWidth: .infinity)
        .padding(.vertical, DesignTokens.Spacing.medium)
    }

    private func passedCheckChip(title: String, count: Int) -> some View {
        HStack(spacing: DesignTokens.Spacing.small) {
            Image(systemName: DesignTokens.Icons.check)
                .font(.caption.weight(.bold))
                .foregroundStyle(Color.theme.green)
            Text(title)
                .font(.caption)
                .foregroundStyle(.appText)
                .lineLimit(1)
            Spacer()
            Text("\(count)")
                .font(.caption.weight(.semibold).monospacedDigit())
                .foregroundStyle(.appSecondary)
        }
        .padding(.horizontal, DesignTokens.Spacing.medium)
        .padding(.vertical, DesignTokens.Spacing.small)
        .background(Color.appBackground.opacity(DesignTokens.Opacity.medium))
        .clipShape(RoundedRectangle(cornerRadius: DesignTokens.Spacing.smallRadius, style: .continuous))
    }

    @ViewBuilder
    private func bentoIssueGroup(title: String, issues: [LintIssue], icon: String, color: Color) -> some View {
        if !issues.isEmpty {
            VStack(alignment: .leading, spacing: DesignTokens.Spacing.small) {
                InsightSectionHeader(title: title, icon: icon, color: color)
                VStack(spacing: 0) {
                    ForEach(issues) { issue in
                        LintIssueRow(issue: issue)
                            .padding(.vertical, DesignTokens.Spacing.small)
                        if issue.id != issues.last?.id {
                            Divider().opacity(DesignTokens.Opacity.subtle)
                        }
                    }
                }
            }
        }
    }
}
