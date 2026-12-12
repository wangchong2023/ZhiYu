//
//  PerformanceDashboardView.swift
//  ZhiYu
//
//  Created by Antigravity on 2026/05/23.
//  Copyright © 2026 WangChong. All rights reserved.
//
//  系统层级：[L3] 表现层
//  核心职责：构建 PerformanceDashboard 界面的 UI 视图层组件。
//
import SwiftUI
import UFPDesignSystem

// MARK: - Performance Dashboard View
/// 性能监控看板主视图
/// 负责实时展示内存占用、页面规模、图谱密度及核心算法耗时，帮助开发者诊断系统性能瓶颈
struct PerformanceDashboardView: View {
    @ObservedObject var service: PerformanceService
    /// 是否作为独立弹窗展示（弹窗态启用统一 AppSheetContainer 顶底栏，嵌入设置页时保持纯内容）
    var isPresentedAsSheet: Bool = false
    @Environment(AppStore.self) var store
    @Environment(\.dismiss) private var dismiss
    @State private var timer: Timer?
    
    private func updateMetricsData() {
        service.updateMemoryUsage()
        service.updatePageMetrics(pageCount: store.pages.count, totalWords: store.pages.reduce(0) { $0 + $1.wordCount })
        service.updateGraphMetrics(nodes: store.totalPages, edges: store.totalConnectionCount)
    }
    
    var body: some View {
        Group {
            if isPresentedAsSheet {
                AppSheetContainer(title: L10n.Common.Perf.title, mode: .inspector()) {
                    metricsScrollContent
                } headerActions: {
                    refreshButton
                }
            } else {
                metricsScrollContent
                    .background(PageBackgroundView(accentColor: .appAccent).ignoresSafeArea())
                    .navigationTitle(L10n.Common.Perf.title)
                    .appNavigationBarTitleDisplayMode(.inline)
                    .toolbar {
                        ToolbarItem(placement: .primaryAction) {
                            refreshButton
                        }
                    }
            }
        }
        .onAppear {
            updateMetricsData()
            timer?.invalidate()
            timer = Timer.scheduledTimer(withTimeInterval: 10, repeats: true) { _ in
                Task { @MainActor in
                    updateMetricsData()
                }
            }
        }
        .onDisappear {
            timer?.invalidate()
            timer = nil
        }
    }

    private var refreshButton: some View {
        Button {
            updateMetricsData()
        } label: {
            Image(systemName: DesignTokens.Icons.refresh)
        }
    }

    private var metricsScrollContent: some View {
        ScrollView {
                VStack(spacing: DesignTokens.Spacing.wide) {
                    // Memory
                    MetricCardView(
                        title: L10n.Common.Perf.memory,
                        value: String(format: "%.1f MB", service.metrics.memoryUsageMB),
                        color: Color.theme.blue
                    )
                    
                    // Page Stats
                    HStack(spacing: DesignTokens.Spacing.medium) {
                        MetricCardView(
                            title: L10n.Common.Perf.pages,
                            value: "\(service.metrics.pageCount)",
                            color: Color.theme.green
                        )
                        MetricCardView(
                            title: L10n.Common.Stat.totalWords,
                            value: "\(service.metrics.totalWords)",
                            color: Color.theme.purple
                        )
                    }
                    
                    // Graph Stats
                    HStack(spacing: DesignTokens.Spacing.medium) {
                        MetricCardView(
                            title: L10n.Common.Perf.nodes,
                            value: "\(service.metrics.graphNodeCount)",
                            color: Color.theme.orange
                        )
                        MetricCardView(
                            title: L10n.Common.Perf.edges,
                            value: "\(service.metrics.graphEdgeCount)",
                            color: Color.theme.pink
                        )
                    }
                    
                    // AI & RAG Stats
                    HStack(spacing: DesignTokens.Spacing.medium) {
                        MetricCardView(
                            title: L10n.Common.Perf.llmCalls,
                            value: "\(service.metrics.llmCallCount)",
                            color: Color.theme.cyan
                        )
                        MetricCardView(
                            title: L10n.Common.Perf.aiSuccessRate,
                            value: String(format: "%.1f%%", service.metrics.aiSuccessRate * FeatureConstants.PercentageBase.full),
                            color: Color.theme.teal
                        )
                    }
                    
                    // Timing
                    VStack(alignment: .leading, spacing: DesignTokens.Spacing.medium) {
                        Text(L10n.Common.Perf.timing)
                            .font(.headline)
                            .foregroundStyle(.appText)
                        
                        TimingRowView(label: L10n.Common.Perf.save, duration: service.metrics.saveDuration, color: Color.theme.green)
                        TimingRowView(label: L10n.Common.Perf.load, duration: service.metrics.loadDuration, color: Color.theme.blue)
                        TimingRowView(label: L10n.Common.Perf.lint, duration: service.metrics.lintDuration, color: Color.theme.orange)
                        TimingRowView(label: L10n.Common.Perf.graphLayout, duration: service.metrics.graphLayoutDuration, color: Color.theme.purple)
                        TimingRowView(label: L10n.Common.Perf.search, duration: service.metrics.searchDuration, color: Color.theme.pink)
                        TimingRowView(label: L10n.Common.Perf.ragChain, duration: service.metrics.ragChainDuration, color: Color.theme.cyan)
                    }
                    .cardStyle(horizontalPadding: DesignTokens.Spacing.standardPadding, verticalPadding: DesignTokens.Spacing.standardPadding, backgroundOpacity: DesignTokens.Opacity.solid, cornerRadius: DesignTokens.SystemRadius.card)
                    
                    // Last Updated
                    Text(L10n.Common.Perf.lastUpdated + ": " + service.metrics.lastUpdated.formatted(Date.FormatStyle(locale: Localized.currentLocale)))
                        .font(.caption)
                        .foregroundStyle(.appSecondary)
                }
                .commonContentPadding(horizontal: DesignTokens.Spacing.standardPadding, vertical: DesignTokens.Spacing.standardPadding)
            }
    }
}

// MARK: - Metric Card
/// 性能指标卡片小组件 — 无图标，参考页面顶部摘要栏风格
struct MetricCardView: View {
    let title: String
    let value: String
    let color: Color
    
    var body: some View {
        HStack(spacing: DesignTokens.Spacing.small) {
            RoundedRectangle(cornerRadius: DesignTokens.Spacing.microRadius)
                .fill(color)
                .frame(width: DesignTokens.IconSize.atomic, height: DesignTokens.Spacing.huge)
            
            VStack(alignment: .leading, spacing: DesignTokens.Spacing.atomic) {
                Text(value)
                    .font(.subheadline.weight(.semibold))
                    .foregroundStyle(.appText)
                Text(title)
                    .font(.caption2)
                    .foregroundStyle(.appSecondary)
            }
            Spacer()
        }
        .padding(DesignTokens.Spacing.medium)
        .frame(maxWidth: .infinity)
        .background(Color.appCard)
        .clipShape(RoundedRectangle(cornerRadius: DesignTokens.SystemRadius.card))
    }
}

// MARK: - Timing Row
/// 耗时分析行小组件，具备动态进度条展示
struct TimingRowView: View {
    let label: String
    let duration: TimeInterval
    let color: Color
    
    private var barWidth: CGFloat {
        let maxDuration: CGFloat = 1.0
        return min(CGFloat(duration) / maxDuration, 1.0) * FeatureConstants.TimingBar.maxWidth
    }
    
    var body: some View {
        HStack(spacing: DesignTokens.Spacing.medium) {
            Text(label)
                .font(.subheadline)
                .foregroundStyle(.appText)
                .frame(width: DesignTokens.Metrics.largeIconBoxSize, alignment: .leading)
            
            GeometryReader { geo in
                RoundedRectangle(cornerRadius: DesignTokens.Spacing.microRadius)
                    .fill(color.opacity(DesignTokens.Opacity.shadow))
                    .frame(width: geo.size.width, height: DesignTokens.Spacing.small)
                    .overlay(alignment: .leading) {
                        RoundedRectangle(cornerRadius: DesignTokens.Spacing.microRadius)
                            .fill(color)
                            .frame(width: max(barWidth, duration > 0 ? DesignTokens.Spacing.tiny : 0), height: DesignTokens.Spacing.small)
                    }
            }
            .frame(height: DesignTokens.Spacing.small)
            
            Text(String(format: "%.3fs", duration))
                .font(.caption.monospacedDigit())
                .foregroundStyle(.appSecondary)
                .frame(width: DesignTokens.Metrics.timingLabelWidth, alignment: .trailing)
        }
    }
}
