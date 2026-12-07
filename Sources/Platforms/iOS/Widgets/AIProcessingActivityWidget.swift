//
//  AIProcessingActivityWidget.swift
//  ZhiYu
//
//  Created by Antigravity on 2026/05/23.
//  Copyright © 2026 WangChong. All rights reserved.
//
//  系统层级：[Shared] 平台适配层
//  核心职责：统一灵动岛（Dynamic Island）与锁屏 Live Activity 视图，支持多任务类型图标、
//           完成/失败语义态停留、环形 Gauge 紧凑进度、交互取消与深链直达。
//
import SwiftUI
import WidgetKit
import ActivityKit

/// AI 治理与合成实时活动 Widget
struct AIProcessingActivityWidget: Widget {
    var body: some WidgetConfiguration {
        ActivityConfiguration(for: AIProcessingAttributes.self) { context in
            LockScreenProcessingBanner(context: context)
                .activityBackgroundTint(Color.black.opacity(WidgetVisualConstants.opacitySoft))
                .activitySystemActionForegroundColor(.white)
                .widgetURL(deepLinkURL(for: context.attributes.taskID))
        } dynamicIsland: { context in
            DynamicIsland {
                DynamicIslandExpandedRegion(.leading) {
                    HStack(spacing: WidgetVisualConstants.cardCornerRadius) {
                        Image(systemName: iconName(for: context.state))
                            .foregroundStyle(accentColor(for: context.state.phase))
                            .font(.title3)

                        VStack(alignment: .leading, spacing: WidgetVisualConstants.microCornerRadius) {
                            Text(context.attributes.taskName)
                                .font(.caption.weight(.bold))
                                .foregroundStyle(.white)
                                .lineLimit(1)
                            Text(statusText(for: context.state))
                                .font(.caption2)
                                .foregroundStyle(context.state.phase == .failed ? WidgetSharedConstants.Color.red : .secondary)
                                .lineLimit(1)
                        }
                    }
                }

                DynamicIslandExpandedRegion(.trailing) {
                    VStack(alignment: .trailing, spacing: WidgetVisualConstants.microCornerRadius) {
                        if context.state.phase == .running {
                            Text("\(percentValue(context.state.progress))%")
                                .font(.system(.title3, design: .monospaced).weight(.bold))
                                .foregroundStyle(WidgetSharedConstants.Color.blue)

                            if context.state.estimatedSecondsRemaining > 0 {
                                Text("\(context.state.estimatedSecondsRemaining)s")
                                    .font(.caption2.monospacedDigit())
                                    .foregroundStyle(.secondary)
                            }
                        } else {
                            Image(systemName: phaseBadgeIcon(for: context.state.phase))
                                .font(.title3.weight(.semibold))
                                .foregroundStyle(accentColor(for: context.state.phase))
                        }
                    }
                }

                DynamicIslandExpandedRegion(.bottom) {
                    VStack(spacing: WidgetVisualConstants.widgetCornerRadius) {
                        ProgressView(value: clampedProgress(context.state.progress))
                            .progressViewStyle(.linear)
                            .tint(accentColor(for: context.state.phase))
                            .scaleEffect(x: 1, y: WidgetSharedConstants.LiveActivity.progressBarScale, anchor: .center)
                            .clipShape(Capsule())

                        HStack(spacing: WidgetVisualConstants.cardCornerRadius) {
                            subtitleMetadata(for: context.state)

                            Spacer()

                            if context.state.phase == .running, !context.attributes.taskID.isEmpty {
                                Button(intent: CancelAIProcessingIntent(taskID: context.attributes.taskID)) {
                                    Text(WidgetL10n.cancel)
                                        .font(.caption2.weight(.semibold))
                                        .foregroundStyle(WidgetSharedConstants.Color.red)
                                        .padding(.horizontal, WidgetVisualConstants.cardCornerRadius)
                                        .padding(.vertical, WidgetVisualConstants.microCornerRadius)
                                        .background(Capsule().fill(WidgetSharedConstants.Color.red.opacity(WidgetVisualConstants.opacityGlow)))
                                }
                                .buttonStyle(.plain)
                            } else {
                                Text(timerInterval: context.attributes.startTime...Date().addingTimeInterval(WidgetSharedConstants.LiveActivity.estimatedTaskDuration), countsDown: false)
                                    .font(.system(.caption2, design: .monospaced))
                                    .foregroundStyle(.secondary)
                            }
                        }
                    }
                    .padding(.top, WidgetVisualConstants.microCornerRadius)
                }
            } compactLeading: {
                Image(systemName: iconName(for: context.state))
                    .foregroundStyle(accentColor(for: context.state.phase))
                    .font(.caption.weight(.bold))
            } compactTrailing: {
                if context.state.phase == .running {
                    Text("\(percentValue(context.state.progress))%")
                        .font(.system(.caption2, design: .monospaced).weight(.bold))
                        .foregroundStyle(WidgetSharedConstants.Color.blue)
                } else {
                    Image(systemName: phaseBadgeIcon(for: context.state.phase))
                        .font(.caption.weight(.bold))
                        .foregroundStyle(accentColor(for: context.state.phase))
                }
            } minimal: {
                Gauge(value: clampedProgress(context.state.progress), in: WidgetSharedConstants.LiveActivity.minProgress...WidgetSharedConstants.LiveActivity.maxProgress) {
                    Image(systemName: iconName(for: context.state))
                }
                .gaugeStyle(.accessoryCircularCapacity)
                .tint(accentColor(for: context.state.phase))
            }
            .widgetURL(deepLinkURL(for: context.attributes.taskID))
        }
    }

    @ViewBuilder
    private func subtitleMetadata(for state: AIProcessingAttributes.ContentState) -> some View {
        if state.kind == .synthesis && state.sourceCount > 0 {
            Label("\(state.sourceCount) \(WidgetL10n.source)", systemImage: WidgetSharedConstants.Icon.doc)
                .font(.caption2)
                .foregroundStyle(.secondary)
        } else if !state.currentFileName.isEmpty {
            Text(state.currentFileName)
                .font(.caption2)
                .foregroundStyle(.secondary)
                .lineLimit(1)
        }
    }

    private func clampedProgress(_ raw: Double) -> Double {
        guard raw.isFinite else { return WidgetSharedConstants.LiveActivity.minProgress }
        return min(max(raw, WidgetSharedConstants.LiveActivity.minProgress), WidgetSharedConstants.LiveActivity.maxProgress)
    }

    private func percentValue(_ raw: Double) -> Int {
        Int((clampedProgress(raw) * WidgetSharedConstants.LiveActivity.percentScale).rounded())
    }

    private func iconName(for state: AIProcessingAttributes.ContentState) -> String {
        switch state.phase {
        case .completed:
            return WidgetSharedConstants.Icon.check
        case .failed:
            return WidgetSharedConstants.Icon.exclamation
        case .running:
            switch state.kind {
            case .synthesis: return WidgetSharedConstants.Icon.sparkles
            case .ingestOCR: return WidgetSharedConstants.Icon.ocr
            case .voiceNote: return WidgetSharedConstants.Icon.mic
            }
        }
    }

    private func phaseBadgeIcon(for phase: ActivityPhase) -> String {
        switch phase {
        case .running: return WidgetSharedConstants.Icon.bolt
        case .completed: return WidgetSharedConstants.Icon.check
        case .failed: return WidgetSharedConstants.Icon.exclamation
        }
    }

    private func accentColor(for phase: ActivityPhase) -> Color {
        switch phase {
        case .running: return WidgetSharedConstants.Color.blue
        case .completed: return WidgetSharedConstants.Color.green
        case .failed: return WidgetSharedConstants.Color.red
        }
    }

    private func statusText(for state: AIProcessingAttributes.ContentState) -> String {
        if state.phase == .failed, let errorMessage = state.errorMessage, !errorMessage.isEmpty {
            return errorMessage
        }
        return state.status
    }

    private func deepLinkURL(for taskID: String) -> URL? {
        guard !taskID.isEmpty else { return URL(string: WidgetSharedConstants.DeepLink.taskCenter) }
        return URL(string: "\(WidgetSharedConstants.DeepLink.taskCenter)/\(taskID)")
    }
}

/// 锁屏实时活动卡片
private struct LockScreenProcessingBanner: View {
    let context: ActivityViewContext<AIProcessingAttributes>

    var body: some View {
        let tint: Color = switch context.state.phase {
        case .running: WidgetSharedConstants.Color.blue
        case .completed: WidgetSharedConstants.Color.green
        case .failed: WidgetSharedConstants.Color.red
        }
        let clamped = min(max(context.state.progress, WidgetSharedConstants.LiveActivity.minProgress), WidgetSharedConstants.LiveActivity.maxProgress)
        let percent = Int((clamped * WidgetSharedConstants.LiveActivity.percentScale).rounded())

        HStack(spacing: WidgetVisualConstants.buttonCornerRadius) {
            Image(systemName: context.state.phase == .failed ? WidgetSharedConstants.Icon.exclamation : WidgetSharedConstants.Icon.sparkles)
                .foregroundStyle(tint)
                .font(.title2)
                .frame(width: WidgetVisualConstants.circleSize, height: WidgetVisualConstants.circleSize)
                .background(tint.opacity(WidgetVisualConstants.opacityGlow))
                .clipShape(Circle())

            VStack(alignment: .leading, spacing: WidgetVisualConstants.microCornerRadius) {
                HStack {
                    Text(context.attributes.taskName)
                        .font(.subheadline.weight(.bold))
                        .foregroundStyle(.white)
                    Spacer()
                    Text("\(percent)%")
                        .font(.system(.subheadline, design: .monospaced).weight(.bold))
                        .foregroundStyle(tint)
                }

                ProgressView(value: clamped)
                    .tint(tint)

                Text(context.state.errorMessage ?? context.state.status)
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .lineLimit(1)
            }
        }
        .padding()
    }
}
