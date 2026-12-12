//
//  KnowledgeDashboardView.swift
//  ZhiYu
//
//  Created by Antigravity on 2026/05/23.
//  Copyright © 2026 WangChong. All rights reserved.
//
//  系统层级：[L3] 表现层
//  核心职责：构建 KnowledgeDashboard 界面的 UI 视图层组件。
//
import SwiftUI
import Dependencies
import UFPDesignSystem

struct KnowledgeDashboardView: View {
    @Dependency(\.toastService) private var toastManager
    @Environment(AppStore.self) var store
    @Environment(Router.self) var router
    @Environment(ThemeManager.self) var themeManager
    @Environment(\.horizontalSizeClass) var horizontalSizeClass
    @Environment(\.interfaceIdiom) private var idiom
    @Environment(\.isWideCanvas) private var isWideCanvas
    
    // 使用协调器管理状态与交互
    @State private var coordinator = DashboardCoordinator()
    @State private var showDensityInfo = false
    
    var body: some View {
        @Bindable var coordinator = coordinator
        ZStack(alignment: .top) {
            // 1. 统一单层主题背景（与其他页面完全对齐，消除切页色差与额外模糊开销）
            themeManager.pageBackground()
                .ignoresSafeArea()
            
            ScrollView {
                if isWideCanvas {
                    wideBentoDashboard
                        .padding(DesignTokens.Spacing.wide)
                        .padding(.bottom, DesignTokens.Spacing.huge)
                } else {
                    VStack(alignment: .leading, spacing: DesignTokens.Spacing.huge) {
                        AIProcessingStatusBanner()
                            .padding(.bottom, -DesignTokens.Spacing.standardPadding)
                            
                        metricSection
                        NavigationLink {
                            MedalWallView()
                        } label: {
                            MedalWallEntryCard()
                        }
                        .buttonStyle(.plain)
                        densityChartSection
                        dailyInsightsSection
                        hotTopicsSection
                    }
                    .padding()
                    .padding(.bottom, DesignTokens.ComponentSpacing.chartHalfHeight)
                }
            }
            .scrollIndicators(.hidden)
            
        }
        .appTabToolbar(title: L10n.Common.Sidebar.dashboard, showVaultBadge: false)
        .task(id: store.pages.count) {
            guard !Task.isCancelled else { return }
            await coordinator.refreshAll(store: store)
        }
    }
    
    // MARK: - Sub-Sections

    /// 宽画布 2 列 Bento 仪表盘（macOS / iPadOS 横屏）
    private var wideBentoDashboard: some View {
        VStack(alignment: .leading, spacing: DesignTokens.Spacing.loosePadding) {
            AIProcessingStatusBanner()

            HStack(alignment: .top, spacing: DesignTokens.Spacing.standardPadding) {
                metricSection
                    .frame(maxWidth: .infinity)
                NavigationLink {
                    MedalWallView()
                } label: {
                    MedalWallEntryCard()
                }
                .buttonStyle(.plain)
                .frame(maxWidth: .infinity)
            }

            HStack(alignment: .top, spacing: DesignTokens.Spacing.loosePadding) {
                VStack(alignment: .leading, spacing: DesignTokens.Spacing.loosePadding) {
                    densityChartSection
                    dailyInsightsSection
                }
                .frame(maxWidth: .infinity, alignment: .topLeading)

                VStack(alignment: .leading, spacing: DesignTokens.Spacing.loosePadding) {
                    hotTopicsSection
                }
                .frame(maxWidth: FeatureConstants.WorkspaceV2.knowledgeListMaxWidth, alignment: .topLeading)
            }
        }
    }
    
    private var metricSection: some View {
        // 1. 核心指标概览
        HStack(spacing: DesignSystem.Grid.standardSpacing) {
            InsightMetricCard(
                title: L10n.Dashboard.totalPages,
                value: "\(store.pages.count)",
                icon: DesignTokens.Icons.documentFill,
                color: .appAccent,
                unit: L10n.Dashboard.pageListPages,
                trend: nil,
                layout: .dashboard
            )
            InsightMetricCard(
                title: L10n.Dashboard.totalLinks,
                value: "\(coordinator.totalLinks)",
                icon: DesignTokens.Icons.network,
                color: .appConcept,
                unit: L10n.Dashboard.pageListLinks,
                trend: nil,
                layout: .dashboard
            )
        }
    }
    
    private var densityChartSection: some View {
        // 2. 连接密度图表 (语义分块质量)
        VStack(alignment: .leading, spacing: DesignTokens.Spacing.tightPadding) {
            // 标题 (边框外左上角)
            HStack {
                InsightDashboardSectionTitle(icon: DesignTokens.Icons.network, title: L10n.Dashboard.density, infoAction: { showDensityInfo.toggle() })
                    .buttonStyle(.plain)
                
                Spacer()
                
                Button(action: {
                    HapticFeedback.shared.trigger(.selection)
                    router.navigate(to: .graph)
                }) {
                    HStack(spacing: DesignTokens.Spacing.tiny) {
                        Image(systemName: DesignTokens.Icons.circleGrid3x3Fill)
                        Text(L10n.Dashboard.graphShortcut)
                    }
                    .font(.system(size: DesignTokens.Typography.caption2FontSize, weight: .bold))
                    .insightGlassCapsule(color: .appAccent)
                }
                .buttonStyle(.plain)
            }
            .padding(.leading, DesignTokens.Spacing.tiny)
            
            if showDensityInfo {
                Text(L10n.Dashboard.densityDesc)
                    .font(.caption)
                    .foregroundColor(.appSecondary)
                    .padding(.bottom, DesignTokens.Spacing.tiny)
                    .padding(.leading, DesignTokens.Spacing.tiny)
            }
            
            // 卡片内容 (应用统一容器外框)
            VStack(alignment: .leading, spacing: DesignTokens.Spacing.standardPadding) {
                if coordinator.densityData.isEmpty {
                    emptyView
                } else {
                    ConnectionDensityChartView(items: coordinator.densityData)
                        .padding(.bottom, DesignTokens.Spacing.tiny)
                    
                    // 💡 完美的「图例与 X 轴含义说明单行看板」 (Legend & X-Axis Note Panel)
                    // 左右完美对称，信息量饱满且布局轻盈开阔，彻底移除了沉重的胶囊和重复的“纵轴说明”
                    HStack {
                        // 左侧图例（带高亮圆点，富有呼吸感和大厂精致度）
                        HStack(spacing: DesignTokens.Spacing.small) {
                            legendDot(color: Color.appAccent, text: L10n.Dashboard.densityOutbound)
                            legendDot(
                                color: idiom == .mac ? Color.appSecondary.opacity(DesignTokens.Opacity.prominent) : Color.theme.purple,
                                text: L10n.Dashboard.densityInbound
                            )
                        }
                        
                        Spacer()
                        
                        // 右侧双轴物理含义释义 (箭头+含义，通过 | 分隔，完美揭示空间物理轴方向)
                        HStack(spacing: DesignTokens.Spacing.tiny) {
                            axisLegend(icon: DesignTokens.Icons.arrowUp, text: L10n.Dashboard.axisPages)
                            
                            Text("")
                                .font(.system(size: DesignTokens.Typography.caption2FontSize, weight: .bold))
                                .foregroundStyle(.appAccent.opacity(DesignTokens.Opacity.disabled))
                            
                            axisLegend(icon: DesignTokens.Icons.arrowRight, text: L10n.Dashboard.axisRelations)
                        }
                    }
                    .padding(.bottom, DesignTokens.Spacing.tiny)
                }
            }
            .appContainer(padding: true) // 应用统一容器样式
        }
    }
    
    private var dailyInsightsSection: some View {
        // 3. 每日灵感 (AI 合成摘要预览)
        VStack(alignment: .leading, spacing: DesignTokens.Spacing.tightPadding) {
            HStack {
                Image(systemName: DesignTokens.Icons.sparkles)
                    .font(.caption)
                    .foregroundStyle(.appAccent)
                Text(L10n.Dashboard.dailyInsights)
                    .font(.headline)
                Spacer()
                Button(action: { Task { await coordinator.refreshInsights() } }) {
                    infoButtonIcon(DesignTokens.Icons.refresh)
                }
                .buttonStyle(.plain)
                .disabled(coordinator.isGeneratingInsights)
            }
            
            VStack(alignment: .leading, spacing: DesignTokens.Spacing.medium) {
                if coordinator.isGeneratingInsights {
                    HStack {
                        Spacer()
                        ProgressView()
                            .scaleEffect(DesignTokens.Animations.inlineProgressScale)
                        Text(L10n.Dashboard.insightsLoading)
                            .font(.subheadline)
                            .foregroundColor(.appSecondary)
                            .italic()
                        Spacer()
                    }
                    .padding(.vertical, DesignTokens.Spacing.wide)
                } else if let recap = coordinator.dailyRecap {
                    Button(action: {
                        HapticFeedback.shared.trigger(.selection)
                        if store.pages.contains(where: { $0.id == recap.targetPageID }) {
                            router.navigateToPage(id: recap.targetPageID)
                        } else {
                            toastManager.show(type: .info, message: L10n.Dashboard.insightsPageDeleted)
                        }
                    }) {
                        VStack(alignment: .leading, spacing: DesignTokens.Spacing.small) {
                            Text(recap.targetPageTitle)
                                .font(.system(size: DesignTokens.Typography.subheadlineFontSize, weight: .bold))
                                .foregroundColor(.appAccent)
                            
                            Text(recap.insight)
                                .font(.system(size: DesignTokens.Metrics.dashboardLabelSize))
                                .foregroundColor(.appText)
                                .lineSpacing(DesignTokens.Spacing.tiny)
                                .multilineTextAlignment(.leading)
                            
                            if !recap.suggestedConnection.isEmpty {
                                HStack(alignment: .top, spacing: DesignTokens.Spacing.tiny) {
                                    Image(systemName: DesignTokens.Icons.concept)
                                        .font(.system(size: DesignTokens.Typography.caption2FontSize))
                                        .foregroundColor(.theme.orange)
                                    Text(recap.suggestedConnection)
                                        .font(.system(size: DesignTokens.Typography.captionFontSize, weight: .medium))
                                        .foregroundColor(.appSecondary)
                                        .multilineTextAlignment(.leading)
                                }
                                .padding(.top, DesignTokens.Spacing.tiny)
                            }
                        }
                    }
                    .buttonStyle(.plain)
                    .accessibilityIdentifier("DailyRecapCard")
                } else {
                    Text(L10n.Dashboard.insightsEmpty)
                        .font(.subheadline)
                        .foregroundColor(.appSecondary)
                        .frame(maxWidth: .infinity, alignment: .center)
                }
            }
            .padding(DesignSystem.Layout.cardContentPadding) // 使用标准卡片内边距 (16pt)
            .modifier(DashboardCardSurfaceModifier(isMac: idiom == .mac, accentColor: .appAccent))
        }
    }
    
    private var hotTopicsSection: some View {
        // 4. 热门领域 (PageType 分布)
        VStack(alignment: .leading, spacing: DesignTokens.Spacing.medium) {
            InsightDashboardSectionTitle(icon: DesignTokens.Icons.grid, title: L10n.Dashboard.hotTopics)

            let visibleItems = PageType.allVisibleCases.compactMap { type -> (type: PageType, count: Int)? in
                let count = store.pages.filter { $0.pageType == type }.count
                return count > 0 ? (type, count) : nil
            }
            let totalVisibleCount = max(visibleItems.reduce(0) { $0 + $1.count }, 1)

            if isWideCanvas {
                VStack(spacing: DesignTokens.Spacing.medium) {
                    ForEach(visibleItems, id: \.type) { item in
                        Button(action: {
                            HapticFeedback.shared.trigger(.selection)
                            router.navigate(to: .pageList(filterType: item.type))
                        }) {
                            HotTopicMedal(
                                category: item.type.displayName,
                                count: item.count,
                                totalCount: totalVisibleCount,
                                icon: item.type.icon,
                                color: Color.fromModelColorName(item.type.colorName)
                            )
                        }
                        .buttonStyle(.plain)
                    }
                }
            } else {
                AppAdaptiveGrid(spacing: DesignSystem.Grid.standardSpacing) {
                    ForEach(visibleItems, id: \.type) { item in
                        Button(action: {
                            HapticFeedback.shared.trigger(.selection)
                            router.navigate(to: .pageList(filterType: item.type))
                        }) {
                            HotTopicMedal(
                                category: item.type.displayName,
                                count: item.count,
                                totalCount: totalVisibleCount,
                                icon: item.type.icon,
                                color: Color.fromModelColorName(item.type.colorName)
                            )
                        }
                        .buttonStyle(.plain)
                    }
                }
            }
        }
    }

    /// 密度图表图例圆点项（圆点 + 文本）
    @ViewBuilder
    private func legendDot(color: Color, text: String) -> some View {
        HStack(spacing: DesignTokens.Spacing.atomic) {
            Circle()
                .fill(color)
                .frame(width: DesignTokens.IconSize.atomic, height: DesignTokens.IconSize.atomic)
            Text(text)
                .font(.system(size: DesignTokens.Typography.caption2FontSize, weight: .bold, design: .rounded))
                .foregroundStyle(.appSecondary)
        }
    }

    /// 密度图表轴向图例项（箭头图标 + 文本）
    @ViewBuilder
    private func axisLegend(icon: String, text: String) -> some View {
        HStack(spacing: DesignTokens.Spacing.atomic) {
            Image(systemName: icon)
                .font(.system(size: DesignTokens.SystemFontSize.micro, weight: .bold))
                .foregroundColor(.appAccent)
            Text(text)
                .font(.system(size: DesignTokens.Typography.caption2FontSize, weight: .bold, design: .rounded))
                .foregroundStyle(.appSecondary)
        }
    }
}

// MARK: - 辅助组件

/// 热门领域勋章 (横向卡片)
struct HotTopicMedal: View {
    @Environment(\.interfaceIdiom) private var idiom
    let category: String
    let count: Int
    var totalCount: Int = 0
    let icon: String
    let color: Color

    private var shareRatio: Double {
        guard totalCount > 0 else { return .zero }
        return min(max(Double(count) / Double(totalCount), .zero), 1.0)
    }

    var body: some View {
        let iconTint = idiom == .mac ? Color.appSecondary : color
        let barTint = idiom == .mac ? Color.appAccent : color
        VStack(alignment: .leading, spacing: DesignTokens.Spacing.small) {
            HStack(spacing: DesignTokens.Spacing.medium) {
                ZStack {
                    Circle()
                        .fill(idiom == .mac ? Color.appCard : color.opacity(DesignTokens.Colors.Opacity.glassOpacity))
                        .frame(width: DesignTokens.Metrics.iconBoxSize, height: DesignTokens.Metrics.iconBoxSize)
                    Image(systemName: icon)
                        .font(.system(size: DesignTokens.Typography.headlineFontSize))
                        .foregroundColor(iconTint)
                }

                VStack(alignment: .leading, spacing: DesignTokens.Spacing.atomic) {
                    Text(category)
                        .font(.system(size: DesignTokens.Typography.bodyFontSize, weight: .semibold))
                        .foregroundColor(.appText)
                        .lineLimit(1)
                    Text("\(count) " + L10n.Dashboard.pageListPages)
                        .font(.caption.monospacedDigit())
                        .foregroundColor(.appSecondary)
                        .lineLimit(1)
                }

                Spacer(minLength: DesignTokens.Spacing.tiny)

                Image(systemName: DesignTokens.Icons.forward)
                    .font(.caption2.weight(.semibold))
                    .foregroundStyle(.appSecondary)
            }

            if totalCount > 0 {
                GeometryReader { proxy in
                    ZStack(alignment: .leading) {
                        Capsule()
                            .fill(barTint.opacity(DesignTokens.Opacity.subtle))
                        Capsule()
                            .fill(barTint)
                            .frame(width: max(proxy.size.width * shareRatio, DesignTokens.Spacing.small))
                    }
                }
                .frame(height: DesignTokens.Spacing.tiny)
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(DesignTokens.Spacing.standardPadding)
        .modifier(DashboardCardSurfaceModifier(isMac: idiom == .mac, accentColor: color))
    }
}

/// 桌面端收敛为沉静中性表面 + 极细描边；移动端维持原主题卡片样式
private struct DashboardCardSurfaceModifier: ViewModifier {
    let isMac: Bool
    let accentColor: Color

    func body(content: Content) -> some View {
        if isMac {
            content
                .background(Color.appCard.opacity(DesignTokens.Opacity.dim))
                .clipShape(RoundedRectangle(cornerRadius: DesignTokens.Spacing.standardRadius))
                .overlay(
                    RoundedRectangle(cornerRadius: DesignTokens.Spacing.standardRadius)
                        .strokeBorder(Color.appBorder.opacity(DesignTokens.Opacity.dim), lineWidth: DesignTokens.SystemStroke.hairline)
                )
        } else {
            content
                .appMetricCardStyle(color: accentColor, cornerRadius: DesignTokens.Spacing.standardRadius)
        }
    }
}

private var emptyView: some View {
    VStack {
        Image(systemName: DesignTokens.Icons.chartBar)
            .font(.largeTitle)
            .foregroundColor(.appSecondary.opacity(DesignTokens.Opacity.medium))
        Text(L10n.Common.Global.noData)
            .font(.caption)
            .foregroundColor(.appSecondary)
    }
    .frame(maxWidth: .infinity, minHeight: DesignTokens.Metrics.chartHeight)
}

// MARK: - 信息按钮图标
@ViewBuilder
private func infoButtonIcon(_ systemName: String) -> some View {
    Image(systemName: systemName)
        .font(.caption)
        .foregroundColor(.appSecondary)
}
