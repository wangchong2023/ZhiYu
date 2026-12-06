//
//  LintRuleManager.swift
//  ZhiYu
//
//  Created by Antigravity on 2026/05/23.
//  Copyright © 2026 WangChong. All rights reserved.
//
//  系统层级：[L3] 表现层
//  核心职责：AI 治理建议面板 — 重构建议列表 / 潜在链接发现 / 建议操作行。
//

import SwiftUI
import UFPDesignSystem

// MARK: - AI 建议面板

/// AI 建议内容面板：展示重构建议与潜在链接发现
struct LintAISuggestionsPanel: View {
    let aiStore: AIWorkflowStore

    var body: some View {
        VStack {
            if aiStore.refactorSuggestions.isEmpty && aiStore.potentialLinks.isEmpty {
                emptyAIView
            } else {
                List {
                    if !aiStore.refactorSuggestions.isEmpty {
                        Section(L10n.Lint.refactorSection) {
                            ForEach(aiStore.refactorSuggestions) { suggestion in
                                RefactorSuggestionRow(suggestion: suggestion)
                                    .swipeActions(edge: .trailing, allowsFullSwipe: true) {
                                        ignoreSwipeAction {
                                            withAnimation {
                                                aiStore.removeRefactorSuggestion(id: suggestion.id)
                                            }
                                        }
                                    }
                            }
                        }
                    }

                    if !aiStore.potentialLinks.isEmpty {
                        Section(L10n.Lint.linkDiscoverySection) {
                            ForEach(aiStore.potentialLinks) { link in
                                PotentialLinkRow(link: link)
                                    .swipeActions(edge: .trailing, allowsFullSwipe: true) {
                                        ignoreSwipeAction {
                                            withAnimation {
                                                aiStore.removePotentialLink(id: link.id)
                                            }
                                        }
                                    }
                            }
                        }
                    }
                }
                .adaptiveListStyle()
                .scrollContentBackground(.hidden)
            }
        }
    }

    /// 忽略建议的滑动操作按钮（destructive 样式 + ignore 标签）
    @ViewBuilder
    private func ignoreSwipeAction(perform action: @escaping () -> Void) -> some View {
        Button(role: .destructive, action: action) {
            Label(L10n.Common.ignore, systemImage: DesignTokens.Icons.privacyMode)
        }
    }

    private var emptyAIView: some View {
        VStack(spacing: DesignTokens.Spacing.standardPadding) {
            Spacer()
            Image(systemName: DesignTokens.Icons.sparkles)
                .font(.system(size: DesignTokens.Spacing.Lint.emptyIconSize))
                .foregroundStyle(.appAccent)
            Text(L10n.Lint.noAISuggestions)
                .font(.title3.weight(.semibold))
            Text(L10n.Lint.noAISuggestionsHint)
                .font(.subheadline)
                .foregroundStyle(.appSecondary)
                .multilineTextAlignment(.center)
                .padding(.horizontal)
            Spacer()
        }
    }
}

/// 宽画布右栏 50% Bento 卡：AI 深度治理建议（空态内置能力标签与一键扫描 CTA，消除空白空洞）
struct LintAISuggestionsBentoCard: View {
    let aiStore: AIWorkflowStore
    let onRunAIScan: () -> Void

    private var totalSuggestionCount: Int {
        aiStore.refactorSuggestions.count + aiStore.potentialLinks.count
    }

    var body: some View {
        VStack(alignment: .leading, spacing: DesignTokens.Spacing.standardPadding) {
            HStack {
                AppSectionHeader(
                    title: L10n.Lint.aiSuggestions,
                    icon: DesignTokens.Icons.sparkles,
                    iconColor: Color.theme.purple
                )
                Spacer()
                Text("\(totalSuggestionCount)")
                    .font(.caption.weight(.bold).monospacedDigit())
                    .foregroundStyle(Color.theme.purple)
                    .padding(.horizontal, DesignTokens.Spacing.small)
                    .padding(.vertical, DesignTokens.Spacing.atomic)
                    .background(Color.theme.purple.opacity(DesignTokens.Opacity.subtle))
                    .clipShape(Capsule())
            }

            Divider().opacity(DesignTokens.Opacity.subtle)

            if totalSuggestionCount == 0 {
                emptyBentoGuide
            } else {
                VStack(alignment: .leading, spacing: DesignTokens.Spacing.medium) {
                    if !aiStore.refactorSuggestions.isEmpty {
                        Text(L10n.Lint.refactorSection)
                            .font(.subheadline.weight(.semibold))
                            .foregroundStyle(.appSecondary)
                        ForEach(aiStore.refactorSuggestions) { suggestion in
                            RefactorSuggestionRow(suggestion: suggestion)
                                .padding(DesignTokens.Spacing.medium)
                                .background(Color.appBackground.opacity(DesignTokens.Opacity.medium))
                                .clipShape(RoundedRectangle(cornerRadius: DesignTokens.Spacing.cardRadius, style: .continuous))
                        }
                    }
                    if !aiStore.potentialLinks.isEmpty {
                        Text(L10n.Lint.linkDiscoverySection)
                            .font(.subheadline.weight(.semibold))
                            .foregroundStyle(.appSecondary)
                        ForEach(aiStore.potentialLinks) { link in
                            PotentialLinkRow(link: link)
                                .padding(DesignTokens.Spacing.medium)
                                .background(Color.appBackground.opacity(DesignTokens.Opacity.medium))
                                .clipShape(RoundedRectangle(cornerRadius: DesignTokens.Spacing.cardRadius, style: .continuous))
                        }
                    }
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

    private var emptyBentoGuide: some View {
        VStack(spacing: DesignTokens.Spacing.medium) {
            ZStack {
                Circle()
                    .fill(Color.theme.purple.opacity(DesignTokens.Opacity.subtle))
                    .frame(width: DesignTokens.IconSize.xxlarge, height: DesignTokens.IconSize.xxlarge)
                Image(systemName: DesignTokens.Icons.sparkles)
                    .font(.title2.weight(.bold))
                    .foregroundStyle(Color.theme.purple)
            }
            .padding(.top, DesignTokens.Spacing.medium)

            Text(L10n.Lint.noAISuggestions)
                .font(.headline)
                .foregroundStyle(.appText)

            Text(L10n.Lint.noAISuggestionsHint)
                .font(.subheadline)
                .foregroundStyle(.appSecondary)
                .multilineTextAlignment(.center)

            HStack(spacing: DesignTokens.Spacing.small) {
                capabilityPill(title: L10n.Lint.refactorSection, icon: DesignTokens.Icons.sparkles)
                capabilityPill(title: L10n.Lint.linkDiscoverySection, icon: DesignTokens.Icons.link)
            }

            Button {
                HapticFeedback.shared.trigger(.selection)
                onRunAIScan()
            } label: {
                HStack(spacing: DesignTokens.Spacing.small) {
                    if aiStore.isScanningAI {
                        ProgressView().controlSize(.small).tint(.white)
                    } else {
                        Image(systemName: DesignTokens.Icons.sparkles)
                            .font(.subheadline.weight(.semibold))
                    }
                    Text(aiStore.isScanningAI ? L10n.Lint.scanning : L10n.Lint.runAIScan)
                        .font(.subheadline.weight(.semibold))
                }
                .foregroundStyle(Color.theme.white)
                .padding(.horizontal, DesignTokens.Spacing.wide)
                .padding(.vertical, DesignTokens.Spacing.small)
                .background(Color.theme.purple)
                .clipShape(Capsule())
                .contentShape(Capsule())
            }
            .buttonStyle(.plain)
            .disabled(aiStore.isScanningAI)
            .padding(.top, DesignTokens.Spacing.tiny)
        }
        .frame(maxWidth: .infinity)
        .padding(.vertical, DesignTokens.Spacing.medium)
    }

    private func capabilityPill(title: String, icon: String) -> some View {
        Label(title, systemImage: icon)
            .font(.caption.weight(.medium))
            .foregroundStyle(Color.theme.purple)
            .padding(.horizontal, DesignTokens.Spacing.medium)
            .padding(.vertical, DesignTokens.Spacing.tiny)
            .background(Color.theme.purple.opacity(DesignTokens.Opacity.subtle))
            .clipShape(Capsule())
    }
}

// MARK: - AI 建议行组件

struct RefactorSuggestionRow: View {
    let suggestion: RefactorSuggestion
    @Environment(AppStore.self) var store

    var body: some View {
        VStack(alignment: .leading, spacing: DesignTokens.Spacing.small) {
            HStack {
                Label(suggestion.type.uppercased(), systemImage: iconName)
                    .font(.caption2.bold())
                    .padding(.horizontal, DesignTokens.Spacing.tightPadding)
                    .padding(.vertical, DesignTokens.Spacing.atomic)
                    .background(color.opacity(DesignTokens.Opacity.medium))
                    .foregroundStyle(color)
                    .clipShape(Capsule())

                Text(suggestion.target)
                    .font(.subheadline.bold())

                Spacer()

                AppBorderedButton(title: L10n.Lint.apply, color: .appAccent, maxWidth: 80) {
                    Task { await store.applyRefactorSuggestion(suggestion) }
                }
            }

            Text(suggestion.reason)
                .font(.caption)
                .foregroundStyle(.appSecondary)

            Text(L10n.Lint.aiFixSuggestion(suggestion.suggestion))
                .font(.caption2)
                .padding(DesignTokens.Spacing.tightPadding)
                .background(Color.appCard)
                .clipShape(RoundedRectangle(cornerRadius: DesignTokens.Spacing.microRadius))
        }
        .padding(.vertical, DesignTokens.Spacing.tiny)
    }

    private var iconName: String {
        switch suggestion.type {
        case FeatureConstants.LintAction.merge: return DesignTokens.Icons.merge
        case FeatureConstants.LintAction.split: return DesignTokens.Icons.branch
        case FeatureConstants.LintAction.rename: return DesignTokens.Icons.cursorIbeam
        default: return DesignTokens.Icons.sparkles
        }
    }

    private var color: Color {
        switch suggestion.type {
        case FeatureConstants.LintAction.merge: return Color.theme.orange
        case FeatureConstants.LintAction.split: return Color.theme.purple
        case FeatureConstants.LintAction.rename: return Color.theme.blue
        default: return .appAccent
        }
    }
}

struct PotentialLinkRow: View {
    let link: PotentialLinkSuggestion
    @Environment(AppStore.self) var store

    var body: some View {
        HStack {
            VStack(alignment: .leading, spacing: DesignTokens.Spacing.tiny) {
                Text(link.sourceTitle)
                    .font(.subheadline.bold())
                HStack(spacing: DesignTokens.Spacing.tiny) {
                    Image(systemName: DesignTokens.Icons.forward)
                        .font(.caption2)
                    Text("[[\(link.targetTitle)]]")
                        .font(.caption)
                        .foregroundStyle(.appAccent)
                }
            }

            Spacer()

            AppBorderedButton(title: L10n.Lint.apply, color: .appAccent, maxWidth: 80) {
                Task { await store.applyPotentialLink(link) }
            }
        }
        .padding(.vertical, DesignTokens.Spacing.tiny)
    }
}
