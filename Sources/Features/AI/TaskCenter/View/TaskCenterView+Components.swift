//
//  TaskCenterView+Components.swift
//  ZhiYu
//
//  Created by Antigravity on 2026/12/04.
//  Copyright © 2026 WangChong. All rights reserved.
//
//  系统层级：[L3] 表现层
//  核心职责：提供 TaskCenterView 任务条目行、任务类型配色及徽章辅助组件。
//

import SwiftUI
import ZhiYuDomain
import UFPDesignSystem

/// 任务条目行组件
/// 负责单个异步任务的进度条展示、状态文本反馈及关联页面的快捷跳转交互
struct TaskRow: View {
    let task: GlobalTask

    /// 任务类型对应的主色（AI 任务紫色，其他为 appAccent）
    private var typeColor: Color {
        task.type == .ai ? Color.theme.purple : Color.appAccent
    }

    var body: some View {
        HStack(spacing: DesignSystem.Task.rowSpacing) {
            // 类型图标与状态
            ZStack(alignment: .bottomTrailing) {
                Circle()
                    .fill(typeColor.opacity(DesignTokens.SystemOpacity.ghost))
                    .frame(width: DesignSystem.Task.iconBoxSize, height: DesignSystem.Task.iconBoxSize)

                Image(systemName: task.type.icon)
                    .font(.system(size: DesignTokens.ComponentSpacing.iconCompact))
                    .foregroundStyle(typeColor)
                    .frame(width: DesignSystem.Task.iconBoxSize, height: DesignSystem.Task.iconBoxSize)

                if !task.isRead && (task.status == .completed || isFailed) {
                    Circle()
                        .fill(Color.theme.red)
                        .frame(width: DesignSystem.Task.statusIndicatorSize, height: DesignSystem.Task.statusIndicatorSize)
                        .overlay(Circle().stroke(Color.appCard, lineWidth: DesignTokens.SystemStroke.selected))
                }
            }

            VStack(alignment: .leading, spacing: DesignTokens.SystemSpacing.tiny) {
                HStack {
                    Text(task.name)
                        .font(.subheadline.bold())
                        .lineLimit(1)
                    if task.associatedPageID != nil {
                        Image(systemName: DesignTokens.Icons.arrowUpRightSquare)
                            .font(.caption2)
                            .foregroundStyle(.appAccent)
                    }
                }

                Text(task.target)
                    .font(.caption2)
                    .foregroundStyle(.appSecondary)
                    .lineLimit(1)

                if case .failed(let error) = task.status {
                    Text(error)
                        .font(.caption2)
                        .foregroundStyle(Color.theme.red)
                        .lineLimit(2)
                        .padding(.top, DesignTokens.Spacing.atomic)
                }
            }

            Spacer()

            VStack(alignment: .trailing, spacing: DesignTokens.Metrics.progressHeight) {
                statusText
                Text(task.startTime.formatted(.dateTime.hour().minute().second().locale(Localized.currentLocale)))
                    .font(.system(size: DesignTokens.Typography.microFontSize - DesignTokens.SystemSpacing.tiny, design: .monospaced)) // 8
                    .foregroundStyle(.appSecondary.opacity(DesignTokens.SystemOpacity.glassStrong))
                    .fixedSize()
            }
        }
        .padding(.vertical, DesignSystem.Task.rowVerticalPadding)
        .opacity(task.isRead ? DesignTokens.Colors.Opacity.disabledOpacity : DesignTokens.Colors.Opacity.fullOpacity)
    }

    private var isFailed: Bool {
        if case .failed = task.status { return true }
        return false
    }

    @ViewBuilder
    private var statusText: some View {
        switch task.status {
        case .pending:
            Text(L10n.AI.Task.statusPending)
                .font(.caption2)
                .foregroundStyle(.appSecondary)
        case .running(let progress, _):
            HStack(spacing: DesignTokens.Spacing.tiny) {
                ProgressView(value: progress)
                    .progressViewStyle(.linear)
                    .frame(width: DesignSystem.Task.progressWidth)
                Text(L10n.AI.Task.running)
                    .font(.caption2)
                    .foregroundStyle(.appAccent)
            }
        case .completed:
            Text(L10n.AI.Task.statusCompleted)
                .font(.caption2)
                .foregroundStyle(Color.theme.green)
        case .failed:
            Text(L10n.AI.Task.statusFailed)
                .font(.caption2.bold())
                .foregroundStyle(Color.theme.red)
        }
    }
}

// MARK: - UI Extensions
extension TaskType {
    var uiColor: Color {
        switch self.defaultColor {
        case FeatureConstants.MockColorName.blue: return Color.theme.blue
        case FeatureConstants.MockColorName.red: return Color.theme.red
        case FeatureConstants.MockColorName.orange: return Color.theme.orange
        case FeatureConstants.MockColorName.purple: return Color.theme.purple
        default: return .appAccent
        }
    }
}

// MARK: - 任务图标徽章辅助
/// 任务图标徽章：Circle 背景 + Image 前景（消除 4 处重复的 Circle+fill+frame+Image 链）
@ViewBuilder
func taskIconBadge(
    color: Color,
    size: CGFloat,
    icon: String,
    iconFont: Font,
    iconColor: Color
) -> some View {
    ZStack {
        Circle()
            .fill(color.opacity(DesignTokens.SystemOpacity.ghost))
            .frame(width: size, height: size)
        Image(systemName: icon)
            .font(iconFont)
            .foregroundStyle(iconColor)
    }
}
