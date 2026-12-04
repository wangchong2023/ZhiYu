//
//  TaskCenterView.swift
//  ZhiYu
//
//  Created by Antigravity on 2026/05/23.
//  Copyright © 2026 WangChong. All rights reserved.
//
//  系统层级：[L3] 表现层
//  核心职责：构建 TaskCenter 界面的 UI 视图层组件。
//
import SwiftUI
import ZhiYuDomain
import Dependencies
import UFPDesignSystem

/// 任务中心宽画布 KPI 与选中状态辅助器（纯函数，支持单元测试）
struct TaskCenterSummary: Equatable {
    let running: Int
    let completed: Int
    let failed: Int
    let total: Int
}

enum TaskCenterSummaryCalculator {
    static func summarize(tasks: [GlobalTask]) -> TaskCenterSummary {
        var running = 0
        var completed = 0
        var failed = 0
        for task in tasks {
            switch task.status {
            case .running, .pending:
                running += 1
            case .completed:
                completed += 1
            case .failed:
                failed += 1
            }
        }
        return TaskCenterSummary(running: running, completed: completed, failed: failed, total: tasks.count)
    }

    static func resolveSelectedTask(currentID: UUID?, in tasks: [GlobalTask]) -> GlobalTask? {
        if let currentID, let matched = tasks.first(where: { $0.id == currentID }) {
            return matched
        }
        return tasks.first
    }
}

// MARK: - 任务中心入口
/// 任务中心主视图
/// 负责全局异步任务（如 AI 扫描、文档导入、知识合成）的队列监控、状态管理与历史追溯
struct TaskCenterView: View {
    @Dependency(\.taskCenter) var taskCenter
    @Environment(AppStore.self) var store
    @Environment(ThemeManager.self) var themeManager
    @Environment(Router.self) var router
    @Environment(\.interfaceIdiom) private var idiom
    @Environment(\.isWideCanvas) private var isWideCanvas
    @State private var showClearConfirm = false
    // 跟踪当前选中的过滤任务类型，为 nil 时展示全部分类
    @State var selectedFilterType: TaskType?
    @State var selectedTaskID: UUID?
    
    var body: some View {
        // swiftlint:disable:next redundant_discardable_let
        let _ = showClearConfirm
        if idiom == .watch {
            WatchFeaturePlaceholderView(placeholderMessage: L10n.Watch.taskCenterPlaceholder)
        } else {
            Group {
                if taskCenter.tasks.isEmpty {
                    ScrollView {
                        VStack(spacing: DesignTokens.Spacing.loosePadding) {
                            statusDashboard
                                .padding(.horizontal, DesignSystem.Task.dashboardPadding)
                            emptyState
                                .padding(.top, DesignTokens.Spacing.loosePadding)
                        }
                        // 追加底部安全间距，确保在小屏或带底部 TabBar 的机型上，描述文字可以完全滚上来
                        .padding(.bottom, DesignTokens.Spacing.huge)
                    }
                } else if isWideCanvas {
                    wideTaskCenterWorkbench
                } else {
                    List {
                        Section {
                            statusDashboard
                                .padding(.vertical, DesignTokens.Spacing.tightPadding)
                        } header: {
                            Text(L10n.AI.Task.categories)
                                .font(.subheadline.bold())
                                .foregroundStyle(.appText)
                        }

                        Section {
                            // 根据选中的过滤条件筛选展示的 Section 分类
                            ForEach(TaskType.allCases.filter { selectedFilterType == nil || $0 == selectedFilterType }, id: \.self) { type in
                                let metrics = taskCenter.metrics(for: type)
                                let tasks = taskCenter.tasks.filter { $0.type == type }

                                if idiom == .watch {
                                    Section {
                                        taskListContent(tasks: tasks)
                                    } header: {
                                        sectionHeader(type: type, metrics: metrics)
                                    }
                                } else {
                                    DisclosureGroup {
                                        taskListContent(tasks: tasks)
                                    } label: {
                                        sectionHeader(type: type, metrics: metrics)
                                    }
                                }
                            }
                        } header: {
                            Text(L10n.AI.Task.listTitle)
                                .font(.subheadline.bold())
                                .foregroundStyle(.appText)
                                .textCase(nil)
                        }
                    }
                    .insetGroupedListStyleIfIOS()
                }
            }
            .appSubPageToolbar(title: L10n.AI.Task.centerTitle)
            .scrollContentBackground(.hidden)
            .background(PageBackgroundView(accentColor: .appAccent))
            .onAppear {
                taskCenter.markAllAsRead()
            }
            .confirmationDialog(
                L10n.AI.Task.clearConfirmTitle,
                isPresented: $showClearConfirm,
                titleVisibility: .visible
            ) {
                Button(L10n.Common.Misc.clearAll, role: .destructive) {
                    taskCenter.reset()
                    HapticFeedback.shared.trigger(.success)
                }
                Button(L10n.Common.cancel, role: .cancel) {}
            } message: {
                Text(L10n.AI.Task.clearConfirmMessage)
            }
        }
    }
    
    // MARK: - 任务列表内容（消除 watchOS/watchOS非重复）
    private func taskListContent(tasks: [GlobalTask]) -> some View {
        Group {
            if tasks.isEmpty {
                Text(L10n.AI.Task.noHistory)
                    .font(.caption)
                    .foregroundStyle(.appSecondary)
                    .padding(.vertical, DesignTokens.Spacing.tightPadding)
            } else {
                ForEach(tasks.sorted(by: { $0.startTime > $1.startTime })) { task in
                    TaskRow(task: task)
                        .contentShape(Rectangle())
                        .onTapGesture {
                            taskCenter.markAsRead(task.id)
                            if let pageID = task.associatedPageID {
                                router.navigateToPage(id: pageID)
                            }
                        }
                }
                .onDelete { indices in
                    let sortedTasks = tasks.sorted(by: { $0.startTime > $1.startTime })
                    indices.forEach { index in
                        taskCenter.removeTask(sortedTasks[index].id)
                    }
                }
            }
        }
    }

    // MARK: - 分类段头（消除 watchOS/watchOS非重复）
    private func sectionHeader(type: TaskType, metrics: TaskCenter.TaskMetrics) -> some View {
        HStack(spacing: DesignTokens.Spacing.medium) {
            taskIconBadge(
                color: taskColor(for: type),
                size: DesignSystem.Task.badgeSize,
                icon: type.icon,
                iconFont: .system(size: DesignSystem.Action.smallIconSize, weight: .bold),
                iconColor: taskColor(for: type)
            )

            VStack(alignment: .leading, spacing: DesignTokens.Spacing.atomic) {
                Text(type.localizedName)
                    .font(.subheadline.bold())
                Text(L10n.AI.Task.historyCount(metrics.total))
                    .font(.caption2)
                    .foregroundStyle(.appSecondary)
            }

            Spacer()

            if metrics.running > 0 {
                HStack(spacing: DesignTokens.Spacing.tiny) {
                    ProgressView()
                        .controlSize(.small)
                    Text("\(metrics.running)")
                        .font(.system(size: DesignTokens.Metrics.dashboardLabelSize, weight: .bold, design: .rounded))
                        .foregroundStyle(taskColor(for: type))
                }
                .padding(.horizontal, DesignTokens.Spacing.tightPadding)
                .padding(.vertical, DesignTokens.Spacing.tiny)
                .background(taskColor(for: type).opacity(DesignTokens.SystemOpacity.ghost))
                .clipShape(RoundedRectangle(cornerRadius: DesignTokens.Spacing.smallRadius))
            }
        }
        .padding(.vertical, DesignTokens.Spacing.tiny)
    }

    // MARK: - Status Dashboard
    private var statusDashboard: some View {
        AppAdaptiveGrid(spacing: DesignSystem.Task.dashboardSpacing) {
            summaryCard(type: .ingest, color: Color.theme.blue)
            summaryCard(type: .healthCheck, color: Color.theme.red)
            summaryCard(type: .aiScan, color: Color.theme.orange)
            summaryCard(type: .synthesis, color: Color.theme.purple)
        }
    }
    
    private func taskColor(for type: TaskType) -> Color {
        type.uiColor
    }
    
    private func summaryCard(type: TaskType, color: Color) -> some View {
        let metrics = taskCenter.metrics(for: type)
        let isSelected = selectedFilterType == type
        let isAnySelected = selectedFilterType != nil
        
        return Group {
            if isWideCanvas {
                wideSummaryCardBody(type: type, color: color, metrics: metrics)
            } else {
                compactSummaryCardBody(type: type, color: color, metrics: metrics)
            }
        }
        .frame(maxWidth: .infinity)
        .appMetricCardStyle(color: color, cornerRadius: DesignTokens.Spacing.standardRadius)
        // 选中状态应用细微的色彩边框，提供强力视觉锚点
        .overlay(
            RoundedRectangle(cornerRadius: DesignTokens.Spacing.standardRadius)
                .stroke(isSelected ? color : Color.clear, lineWidth: DesignTokens.SystemStroke.selected)
        )
        .padding(.vertical, DesignTokens.Spacing.tiny)
        // 阴影和缩放微动效
        .shadow(
            color: Color.theme.black.opacity(isSelected ? DesignTokens.SystemOpacity.ghost : DesignTokens.SystemOpacity.ghost),
            radius: isSelected ? DesignTokens.Spacing.medium : DesignTokens.Spacing.small,
            x: 0,
            y: isSelected ? DesignTokens.Spacing.small : DesignTokens.Spacing.tiny
        )
        .scaleEffect(isSelected ? FeatureConstants.TaskCenterLayout.selectedScale : 1.0)
        // 当过滤了其他类型时，对未选中的卡片进行半透明度弱化
        .opacity(isAnySelected && !isSelected ? DesignTokens.Opacity.soft : 1.0)
        .animation(.fastAnimation, value: selectedFilterType)
        .contentShape(Rectangle())
        .onTapGesture {
            HapticFeedback.shared.trigger(.selection)
            if isSelected {
                selectedFilterType = nil
            } else {
                selectedFilterType = type
            }
        }
    }

    private func wideSummaryCardBody(type: TaskType, color: Color, metrics: TaskCenter.TaskMetrics) -> some View {
        HStack(spacing: DesignTokens.Spacing.medium) {
            summaryCardIcon(type: type, color: color, runningCount: metrics.running)

            VStack(alignment: .leading, spacing: DesignTokens.Spacing.atomic) {
                Text(type.localizedName)
                    .font(.subheadline.weight(.semibold))
                    .foregroundStyle(.appText)
                    .lineLimit(1)
                Text(L10n.AI.Task.historyCount(metrics.total))
                    .font(.caption2)
                    .foregroundStyle(.appSecondary)
                    .lineLimit(1)
            }

            Spacer(minLength: DesignTokens.Spacing.small)

            HStack(alignment: .firstTextBaseline, spacing: DesignTokens.Spacing.atomic) {
                Text("\(metrics.completed)")
                    .font(.title2.weight(.bold).monospacedDigit())
                    .foregroundStyle(.appText)
                Text("/ \(metrics.total)")
                    .font(.caption.weight(.medium).monospacedDigit())
                    .foregroundStyle(.appSecondary.opacity(UIConstants.filterTotalOpacity))
            }
        }
        .padding(.horizontal, DesignTokens.Spacing.standardPadding)
        .padding(.vertical, DesignTokens.Spacing.medium)
    }

    private func compactSummaryCardBody(type: TaskType, color: Color, metrics: TaskCenter.TaskMetrics) -> some View {
        VStack(alignment: .center, spacing: DesignTokens.Spacing.tiny) {
            summaryCardIcon(type: type, color: color, runningCount: metrics.running)

            VStack(spacing: DesignTokens.Spacing.atomic) {
                Text(type.localizedName)
                    .font(.system(size: UIConstants.filterLabelFontSize, weight: .bold))
                    .foregroundStyle(.appSecondary)

                HStack(alignment: .firstTextBaseline, spacing: DesignTokens.Spacing.atomic) {
                    Text("\(metrics.completed)")
                        .font(.system(size: UIConstants.filterCountFontSize, weight: .bold, design: .rounded))
                        .foregroundStyle(.appText)
                    Text("/ \(metrics.total)")
                        .font(.system(size: DesignTokens.Typography.microFontSize, weight: .medium, design: .rounded))
                        .foregroundStyle(.appSecondary.opacity(UIConstants.filterTotalOpacity))
                }
            }
        }
        .padding(.vertical, DesignTokens.Spacing.standardPadding)
    }
    
    private func summaryCardIcon(type: TaskType, color: Color, runningCount: Int) -> some View {
        ZStack {
            Circle()
                .fill(color.opacity(DesignTokens.SystemOpacity.ghost))
                .frame(width: UIConstants.filterIndicatorSize, height: UIConstants.filterIndicatorSize)
            Image(systemName: type.icon)
                .font(.system(size: DesignTokens.Typography.subheadlineFontSize, weight: .bold))
                .foregroundStyle(color)

            if runningCount > 0 {
                Circle()
                    .trim(from: 0, to: 0.8)
                    .stroke(color, lineWidth: DesignTokens.SystemStroke.selected)
                    .frame(width: DesignSystem.Timeline.indicatorSize, height: DesignSystem.Timeline.indicatorSize)
                    .rotationEffect(.degrees(-90))
            }
        }
    }

    private var emptyState: some View {
        VStack(spacing: DesignTokens.Spacing.loosePadding) {
            ZStack {
                Circle()
                    .fill(Color.appAccent.opacity(DesignTokens.SystemOpacity.ghost))
                    .frame(width: DesignSystem.Gallery.displayIconSize, height: DesignSystem.Gallery.displayIconSize)
                
                Image(systemName: DesignTokens.Icons.trayFill)
                    .font(.system(size: DesignSystem.Gallery.splashIconSize - DesignTokens.Spacing.medium))
                    .foregroundStyle(
                        LinearGradient(
                            colors: [.appAccent.opacity(DesignTokens.Colors.Opacity.fullOpacity), .appAccent.opacity(DesignTokens.SystemOpacity.glassStrong)],
                            startPoint: .top,
                            endPoint: .bottom
                        )
                    )
                    .offset(y: DesignTokens.Spacing.tiny)
                
                Image(systemName: DesignTokens.Icons.sparkles)
                    .font(.system(size: DesignSystem.Action.largeIconSize))
                    .foregroundStyle(Color.theme.purple)
                    .offset(x: UIConstants.emptyStateSparkleOffset, y: -UIConstants.emptyStateSparkleOffset)
            }
            
            VStack(spacing: DesignTokens.Spacing.medium) {
                Text(L10n.AI.Task.emptyTitle)
                    .font(.title3.weight(.bold))
                    .foregroundStyle(.appText)
                
                Text(L10n.AI.Task.emptyDesc)
                    .font(.subheadline)
                    .foregroundStyle(.appSecondary)
                    .multilineTextAlignment(.center)
                    .lineSpacing(DesignTokens.SystemSpacing.tiny)
            }
            
            if isWideCanvas {
                VStack(alignment: .leading, spacing: DesignTokens.Spacing.medium) {
                    Text(L10n.AI.Task.howToTrigger)
                        .font(.caption.weight(.bold))
                        .foregroundStyle(.appSecondary)

                    LazyVGrid(
                        columns: Array(
                            repeating: GridItem(.flexible(), spacing: DesignTokens.Spacing.medium),
                            count: FeatureConstants.WorkspaceV2.tagPagesGridColumns
                        ),
                        spacing: DesignTokens.Spacing.medium
                    ) {
                        wideGuideActionCard(
                            icon: DesignTokens.Icons.stethoscope,
                            color: Color.theme.red,
                            title: L10n.AI.Task.guideHealth,
                            desc: L10n.AI.Task.guideHealthDesc
                        ) {
                            router.navigateToTool(.lint)
                        }
                        wideGuideActionCard(
                            icon: DesignTokens.Icons.boltShieldFill,
                            color: Color.theme.orange,
                            title: L10n.AI.Task.guideAIScan,
                            desc: L10n.AI.Task.guideAIScanDesc
                        ) {
                            router.navigateToTool(.lint)
                        }
                        wideGuideActionCard(
                            icon: DesignTokens.Icons.trayArrowDownFill,
                            color: Color.theme.blue,
                            title: L10n.AI.Task.guideIngest,
                            desc: L10n.AI.Task.guideIngestDesc
                        ) {
                            router.selectedTab = .ingest
                        }
                        wideGuideActionCard(
                            icon: DesignTokens.Icons.wandAndStars,
                            color: Color.theme.purple,
                            title: L10n.AI.Task.guideSynthesis,
                            desc: L10n.AI.Task.guideSynthesisDesc
                        ) {
                            router.selectedTab = .synthesis
                        }
                    }
                }
                .frame(maxWidth: DesignTokens.Metrics.macReadableContentWidth)
                .padding(.horizontal, DesignTokens.Spacing.standardPadding)
            } else {
                VStack(alignment: .leading, spacing: DesignTokens.Spacing.standardPadding) {
                    Text(L10n.AI.Task.howToTrigger)
                        .font(.caption.weight(.bold))
                        .foregroundStyle(.appSecondary)
                        .padding(.bottom, DesignTokens.Spacing.tiny)
                    
                    guideRow(icon: DesignTokens.Icons.stethoscope, color: Color.theme.red, title: L10n.AI.Task.guideHealth, desc: L10n.AI.Task.guideHealthDesc)
                    guideRow(icon: DesignTokens.Icons.boltShieldFill, color: Color.theme.orange, title: L10n.AI.Task.guideAIScan, desc: L10n.AI.Task.guideAIScanDesc)
                    guideRow(icon: DesignTokens.Icons.trayArrowDownFill, color: Color.theme.blue, title: L10n.AI.Task.guideIngest, desc: L10n.AI.Task.guideIngestDesc)
                    guideRow(icon: DesignTokens.Icons.wandAndStars, color: Color.theme.purple, title: L10n.AI.Task.guideSynthesis, desc: L10n.AI.Task.guideSynthesisDesc)
                }
                .padding()
                .background(Color.appCard)
                .clipShape(RoundedRectangle(cornerRadius: DesignTokens.Spacing.cardRadius))
                .padding(.horizontal, DesignTokens.SystemSpacing.sectionCompact)
            }
        }
        .frame(maxWidth: .infinity)
        .listRowBackground(Color.clear)
    }

    private func wideGuideActionCard(
        icon: String,
        color: Color,
        title: String,
        desc: String,
        action: @escaping () -> Void
    ) -> some View {
        Button {
            HapticFeedback.shared.trigger(.selection)
            action()
        } label: {
            HStack(spacing: DesignTokens.Spacing.medium) {
                Image(systemName: icon)
                    .font(.system(size: DesignSystem.Action.iconSize, weight: .semibold))
                    .foregroundStyle(color)
                    .frame(width: DesignSystem.Task.badgeSize, height: DesignSystem.Task.badgeSize)
                    .background(color.opacity(DesignTokens.Opacity.subtle))
                    .clipShape(Circle())

                VStack(alignment: .leading, spacing: DesignTokens.Spacing.atomic) {
                    Text(title)
                        .font(.subheadline.weight(.semibold))
                        .foregroundStyle(.appText)
                        .lineLimit(1)
                    Text(desc)
                        .font(.caption)
                        .foregroundStyle(.appSecondary)
                        .lineLimit(FeatureConstants.WorkspaceV2.tagCardSummaryLineLimit)
                        .multilineTextAlignment(.leading)
                }

                Spacer(minLength: DesignTokens.Spacing.tiny)

                Image(systemName: DesignTokens.Icons.forward)
                    .font(.caption.weight(.semibold))
                    .foregroundStyle(.appSecondary)
            }
            .padding(DesignTokens.Spacing.standardPadding)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(Color.appCard.opacity(DesignTokens.Opacity.dim))
            .clipShape(RoundedRectangle(cornerRadius: DesignTokens.Spacing.cardRadius, style: .continuous))
            .overlay(
                RoundedRectangle(cornerRadius: DesignTokens.Spacing.cardRadius, style: .continuous)
                    .strokeBorder(Color.appBorder.opacity(DesignTokens.Opacity.soft), lineWidth: DesignTokens.Spacing.borderWidth)
            )
            .contentShape(RoundedRectangle(cornerRadius: DesignTokens.Spacing.cardRadius, style: .continuous))
        }
        .buttonStyle(.plain)
    }
    
    private func guideRow(icon: String, color: Color, title: String, desc: String) -> some View {
        HStack(spacing: DesignTokens.Spacing.standardPadding) {
            Image(systemName: icon)
                .font(.system(size: DesignSystem.Action.iconSize))
                .foregroundStyle(color)
                .frame(width: DesignSystem.Task.badgeSize, height: DesignSystem.Task.badgeSize)
                .background(color.opacity(DesignTokens.SystemOpacity.ghost))
                .clipShape(Circle())
            
            VStack(alignment: .leading, spacing: DesignTokens.Spacing.atomic) {
                Text(title)
                    .font(.subheadline.weight(.medium))
                    .foregroundStyle(.appText)
                Text(desc)
                    .font(.caption)
                    .foregroundStyle(.appSecondary)
            }
            Spacer()
        }
    }
}

// MARK: - TaskCenterView UI 常量
private enum UIConstants {
    static let filterIndicatorSize: CGFloat = DesignTokens.ComponentSpacing.huge
    static let filterLabelFontSize: CGFloat = DesignTokens.SystemFontSize.caption
    static let filterCountFontSize: CGFloat = DesignTokens.SystemFontSize.title
    static let filterTotalOpacity: Double = DesignTokens.SystemOpacity.overlay
    static let emptyStateSparkleOffset: CGFloat = DesignTokens.SystemSpacing.sectionCompact
}
