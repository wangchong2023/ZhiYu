//
//  TaskCenterView+WideCanvas.swift
//  ZhiYu
//
//  Created by Antigravity on 2026/12/04.
//  Copyright © 2026 WangChong. All rights reserved.
//
//  系统层级：[L3] 表现层
//  核心职责：提供 TaskCenterView 的宽画布双栏监控与执行日志工作台。
//

import SwiftUI
import ZhiYuDomain
import UFPDesignSystem

extension TaskCenterView {
    // MARK: - 宽画布双栏监控与执行日志工作台（macOS / iPadOS 横屏）

    var filteredWideTasks: [GlobalTask] {
        let base = selectedFilterType.map { filter in
            taskCenter.tasks.filter { $0.type == filter }
        } ?? taskCenter.tasks
        return base.sorted { $0.startTime > $1.startTime }
    }

    var activeWideTask: GlobalTask? {
        TaskCenterSummaryCalculator.resolveSelectedTask(currentID: selectedTaskID, in: filteredWideTasks)
    }

    var wideTaskCenterWorkbench: some View {
        let summary = TaskCenterSummaryCalculator.summarize(tasks: taskCenter.tasks)
        return VStack(spacing: .zero) {
            HStack(spacing: DesignTokens.Spacing.medium) {
                kpiStripCard(title: L10n.Common.Workspace.statusBarRunningTasks, value: "\(summary.running)", color: Color.appAccent)
                kpiStripCard(title: L10n.Common.done, value: "\(summary.completed)", color: Color.theme.green)
                kpiStripCard(title: L10n.Common.failed, value: "\(summary.failed)", color: Color.theme.red)
                kpiStripCard(title: L10n.Common.all, value: "\(summary.total)", color: Color.theme.purple)
            }
            .padding(DesignTokens.Spacing.standardPadding)

            Divider()

            AdaptiveSplitPane(
                persistenceKey: FeatureConstants.WorkspaceV2.SplitPersistenceKey.taskCenter,
                minLeadingWidth: FeatureConstants.WorkspaceV2.splitMinWidth,
                defaultLeadingWidth: FeatureConstants.WorkspaceV2.splitDefaultWidth,
                maxLeadingWidth: FeatureConstants.WorkspaceV2.splitMaxWidth
            ) {
                VStack(spacing: DesignTokens.Spacing.small) {
                    ScrollView(.horizontal, showsIndicators: false) {
                        HStack(spacing: DesignTokens.Spacing.small) {
                            FilterPill(title: L10n.Common.all, isSelected: selectedFilterType == nil) {
                                selectedFilterType = nil
                            }
                            ForEach(TaskType.allCases, id: \.self) { type in
                                FilterPill(title: type.localizedName, isSelected: selectedFilterType == type) {
                                    selectedFilterType = (selectedFilterType == type) ? nil : type
                                }
                            }
                        }
                        .padding(.horizontal, DesignTokens.Spacing.medium)
                        .padding(.top, DesignTokens.Spacing.medium)
                    }

                    ScrollView {
                        LazyVStack(spacing: DesignTokens.Spacing.small) {
                            ForEach(filteredWideTasks) { task in
                                let isSelected = activeWideTask?.id == task.id
                                Button {
                                    selectedTaskID = task.id
                                    taskCenter.markAsRead(task.id)
                                } label: {
                                    TaskRow(task: task)
                                        .padding(DesignTokens.Spacing.medium)
                                        .background(Color.appCard.opacity(DesignTokens.Opacity.dim))
                                        .clipShape(RoundedRectangle(cornerRadius: DesignTokens.Spacing.cardRadius))
                                        .overlay(
                                            RoundedRectangle(cornerRadius: DesignTokens.Spacing.cardRadius)
                                                .stroke(
                                                    isSelected ? Color.appAccent : Color.appBorder,
                                                    lineWidth: DesignTokens.Spacing.borderWidth
                                                )
                                        )
                                }
                                .buttonStyle(.plain)
                            }
                        }
                        .padding(DesignTokens.Spacing.medium)
                    }
                }
            } trailing: {
                wideTaskDetailPane
            }
        }
    }

    func kpiStripCard(title: String, value: String, color: Color) -> some View {
        HStack(spacing: DesignTokens.Spacing.small) {
            Circle()
                .fill(color)
                .frame(width: FeatureConstants.WorkspaceV2.statusBarDotSize, height: FeatureConstants.WorkspaceV2.statusBarDotSize)
            VStack(alignment: .leading, spacing: DesignTokens.Spacing.atomic) {
                Text(title)
                    .font(.caption)
                    .foregroundStyle(.appSecondary)
                Text(value)
                    .font(.title3.weight(.bold).monospacedDigit())
                    .foregroundStyle(.appText)
            }
            Spacer()
        }
        .padding(DesignTokens.Spacing.medium)
        .background(Color.appCard.opacity(DesignTokens.Opacity.dim))
        .clipShape(RoundedRectangle(cornerRadius: DesignTokens.Spacing.cardRadius))
        .overlay(
            RoundedRectangle(cornerRadius: DesignTokens.Spacing.cardRadius)
                .stroke(Color.appBorder, lineWidth: DesignTokens.SystemStroke.hairline)
        )
    }

    @ViewBuilder
    var wideTaskDetailPane: some View {
        if let task = activeWideTask {
            ScrollView {
                VStack(alignment: .leading, spacing: DesignTokens.Spacing.standardPadding) {
                    HStack {
                        VStack(alignment: .leading, spacing: DesignTokens.Spacing.tiny) {
                            Text(task.name)
                                .font(.title3.weight(.bold))
                                .foregroundStyle(.appText)
                            Text(task.target)
                                .font(.subheadline)
                                .foregroundStyle(.appSecondary)
                        }
                        Spacer()
                        if let pageID = task.associatedPageID {
                            Button {
                                router.navigateToPage(id: pageID)
                            } label: {
                                Label(L10n.Common.Workspace.openFullPage, systemImage: DesignTokens.Icons.forward)
                                    .font(.caption.weight(.medium))
                            }
                            .buttonStyle(.borderedProminent)
                        }
                    }

                    VStack(alignment: .leading, spacing: DesignTokens.Spacing.small) {
                        Text(L10n.Common.Workspace.pipelineStages)
                            .font(.caption.weight(.semibold))
                            .foregroundStyle(.appSecondary)
                        IngestTimelineView(currentStage: resolvedStage(for: task.status), subLogs: task.subLogs)
                    }
                    .padding(DesignTokens.Spacing.standardPadding)
                    .background(Color.appCard.opacity(DesignTokens.Opacity.dim))
                    .clipShape(RoundedRectangle(cornerRadius: DesignTokens.Spacing.cardRadius))

                    VStack(alignment: .leading, spacing: DesignTokens.Spacing.small) {
                        Text(L10n.Common.Workspace.executionLogs)
                            .font(.caption.weight(.semibold))
                            .foregroundStyle(.appSecondary)
                        if task.subLogs.isEmpty {
                            Text(L10n.AI.Task.noHistory)
                                .font(.caption)
                                .foregroundStyle(.appSecondary)
                        } else {
                            VStack(alignment: .leading, spacing: DesignTokens.Spacing.tiny) {
                                ForEach(Array(task.subLogs.enumerated()), id: \.offset) { _, log in
                                    Text(log)
                                        .font(.system(size: DesignTokens.Typography.captionFontSize, design: .monospaced))
                                        .foregroundStyle(.appText)
                                        .frame(maxWidth: .infinity, alignment: .leading)
                                }
                            }
                        }
                    }
                    .padding(DesignTokens.Spacing.standardPadding)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .background(Color.appBackground.opacity(DesignTokens.Opacity.prominent))
                    .clipShape(RoundedRectangle(cornerRadius: DesignTokens.Spacing.cardRadius))
                    .overlay(
                        RoundedRectangle(cornerRadius: DesignTokens.Spacing.cardRadius)
                            .stroke(Color.appBorder, lineWidth: DesignTokens.SystemStroke.hairline)
                    )
                }
                .padding(DesignTokens.Spacing.standardPadding)
            }
        } else {
            AppEmptyState.simple(
                icon: DesignTokens.Icons.trayFill,
                title: L10n.Common.Workspace.selectPageHint,
                description: L10n.AI.Task.emptyDesc
            )
            .frame(maxWidth: .infinity, maxHeight: .infinity)
        }
    }

    func resolvedStage(for status: TaskStatus) -> TaskStage {
        switch status {
        case .pending: return .pending
        case .running(_, let stage): return stage
        case .completed: return .synthesis
        case .failed: return .general
        }
    }
}
