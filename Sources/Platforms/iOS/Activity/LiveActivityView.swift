//
//  LiveActivityView.swift
//  ZhiYu
//
//  Created by Antigravity on 2026/08/02.
//  Copyright © 2026 WangChong. All rights reserved.
//
//  系统层级：[L3] 表现层 / 平台适配
//  核心职责：iOS 灵动岛 (Dynamic Island) 与锁屏 Live Activity Widget 视图组装
//

import SwiftUI
#if os(iOS) && !targetEnvironment(macCatalyst)
import ActivityKit
import WidgetKit
import UFPDesignSystem

// MARK: - 活动类型图标映射

/// 根据 ActivityKind 返回对应的 SF Symbol 图标名，消除 LiveActivityView 与
/// LockScreenLiveActivityView 中重复的 `iconName(for:)` 方法定义。
func liveActivityIconName(for kind: ActivityKind) -> String {
    switch kind {
    case .synthesis: return DesignTokens.Icons.mindmap
    case .ingestOCR: return DesignTokens.Icons.scan
    case .voiceNote: return DesignTokens.Icons.voiceNote
    }
}

public struct LiveActivityView: Widget {
    public init() {}

    public var body: some WidgetConfiguration {
        ActivityConfiguration(for: AIProcessingAttributes.self) { context in
            // 锁屏界面 (Lock Screen Banner)
            LockScreenLiveActivityView(context: context)
                .activityBackgroundTint(Color.appCard.opacity(DesignTokens.Opacity.soft))
                .activitySystemActionForegroundColor(Color.appAccent)
        } dynamicIsland: { context in
            DynamicIsland {
                // 展开状态 (Expanded Layout)
                DynamicIslandExpandedRegion(.leading) {
                    HStack(spacing: DesignTokens.Spacing.small) {
                        Image(systemName: liveActivityIconName(for: context.state.kind))
                            .foregroundStyle(Color.appAccent)
                            .font(.title3)
                        
                        VStack(alignment: .leading, spacing: DesignTokens.Spacing.atomic) {
                            Text(context.attributes.taskName)
                                .font(.caption.weight(.bold))
                                .foregroundStyle(.primary)
                            Text(context.state.status)
                                .font(.caption2)
                                .foregroundStyle(.secondary)
                                .lineLimit(1)
                        }
                    }
                }
                
                DynamicIslandExpandedRegion(.trailing) {
                    VStack(alignment: .trailing, spacing: DesignTokens.Spacing.atomic) {
                        Text("\(Int(context.state.progress * 100))%")
                            .font(.system(.title3, design: .monospaced).weight(.bold))
                            .foregroundStyle(Color.appAccent)
                        
                        if context.state.estimatedSecondsRemaining > 0 {
                            Text("\(context.state.estimatedSecondsRemaining)s")
                                .font(.caption2)
                                .foregroundStyle(.secondary)
                        }
                    }
                }

                DynamicIslandExpandedRegion(.bottom) {
                    VStack(spacing: DesignTokens.Spacing.tiny) {
                        ProgressView(value: context.state.progress)
                            .tint(Color.appAccent)
                        
                        if context.state.kind == .synthesis && context.state.sourceCount > 0 {
                            HStack {
                                Label(L10n.AI.Synthesis.sourceCount(context.state.sourceCount), systemImage: DesignTokens.Icons.quote)
                                    .font(.caption2)
                                    .foregroundStyle(.secondary)
                                Spacer()
                            }
                        } else if !context.state.currentFileName.isEmpty {
                            HStack {
                                Text(context.state.currentFileName)
                                    .font(.caption2)
                                    .foregroundStyle(.secondary)
                                    .lineLimit(1)
                                Spacer()
                            }
                        }
                    }
                    .padding(.top, DesignTokens.Spacing.tiny)
                }
            } compactLeading: {
                Image(systemName: liveActivityIconName(for: context.state.kind))
                    .foregroundStyle(Color.appAccent)
                    .font(.caption.weight(.bold))
            } compactTrailing: {
                Text("\(Int(context.state.progress * 100))%")
                    .font(.system(.caption2, design: .monospaced).weight(.bold))
                    .foregroundStyle(Color.appAccent)
            } minimal: {
                Gauge(value: min(max(context.state.progress, 0), 1), in: 0...1) {
                    Image(systemName: liveActivityIconName(for: context.state.kind))
                }
                .gaugeStyle(.accessoryCircularCapacity)
                .tint(context.state.phase == .failed ? Color.theme.red : (context.state.phase == .completed ? Color.theme.green : Color.appAccent))
            }
            .widgetURL(URL(string: "zhiyu://task-center"))
        }
    }
}

// MARK: - 锁屏实时卡片 View
private struct LockScreenLiveActivityView: View {
    let context: ActivityViewContext<AIProcessingAttributes>

    var body: some View {
        HStack(spacing: DesignTokens.Spacing.medium) {
            ZStack {
                Circle()
                    .fill(Color.appAccent.opacity(DesignTokens.Opacity.soft))
                    .frame(width: DesignTokens.Spacing.Sidebar.backButtonWidth, height: DesignTokens.Spacing.Sidebar.backButtonWidth)
                
                Image(systemName: liveActivityIconName(for: context.state.kind))
                    .foregroundStyle(Color.appAccent)
                    .font(.title3)
            }

            VStack(alignment: .leading, spacing: DesignTokens.Spacing.atomic) {
                HStack {
                    Text(context.attributes.taskName)
                        .font(.subheadline.weight(.bold))
                        .foregroundStyle(.primary)
                    Spacer()
                    Text("\(Int(context.state.progress * 100))%")
                        .font(.system(.subheadline, design: .monospaced).weight(.bold))
                        .foregroundStyle(Color.appAccent)
                }

                ProgressView(value: context.state.progress)
                    .tint(Color.appAccent)

                Text(context.state.status)
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .lineLimit(1)
            }
        }
        .padding(DesignTokens.Spacing.standardPadding)
    }
}
#endif
