//
//  LintView.swift
//  ZhiYu
//
//  Created by Antigravity on 2026/05/23.
//  Copyright © 2026 WangChong. All rights reserved.
//
//  系统层级：[L3] 表现层
//  核心职责：知识治理中心容器视图 — 组合健康检查 / AI 建议 / 修复建议三个子面板。
//

import SwiftUI
import Dependencies
import UFPDesignSystem

// MARK: - 治理中心入口

/// 知识治理中心主视图容器
/// 负责为健康检查与 AI 建议提供独立的导航上下文，管理顶层治理生命周期
struct LintView: View {
    @Binding var selection: SidebarSelection?
    var body: some View {
        LintViewContent(selection: $selection)
    }
}

// MARK: - 治理中心核心

/// 知识治理核心内容视图
/// 负责健康得分看板（Dashboard）渲染、结构化问题分析、AI 治理建议展示及自动化修复逻辑
struct LintViewContent: View {
    @Dependency(\.toastService) private var toastManager
    @Binding var selection: SidebarSelection?
    @Environment(AppStore.self) var store
    @Environment(AIWorkflowStore.self) var aiStore
    @Environment(Router.self) var router
    @Environment(ThemeManager.self) var themeManager
    @Environment(\.dismiss) var dismiss
    @Environment(\.isWideCanvas) private var isWideCanvas
    @State private var isRunning = false
    @State private var selectedTab = 0 // 0: 健康检查, 1: AI 建议

    // MARK: - UI Helpers

    private var healthColor: Color {
        switch aiStore.healthLevel {
        case .excellent: return Color.theme.green
        case .good: return .appAccent
        case .fair: return Color.theme.orange
        case .poor: return Color.theme.red
        }
    }

    private var buttonGradient: Color {
        selectedTab == 0 ? Color.theme.blue : Color.theme.purple
    }

    var body: some View {
        ZStack {
            PageBackgroundView(accentColor: themeManager.accentColor)
                .ignoresSafeArea()

            if isWideCanvas {
                ScrollView {
                    VStack(spacing: DesignTokens.Spacing.standardPadding) {
                        LintWideHeroOverviewCard(
                            aiStore: aiStore,
                            healthColor: healthColor,
                            isRunning: isRunning,
                            onRunLint: runLint,
                            onRunAIScan: runAIScan
                        )

                        HStack(alignment: .top, spacing: DesignTokens.Spacing.standardPadding) {
                            LintIssuesBentoCard(
                                aiStore: aiStore,
                                healthColor: healthColor
                            )
                            .frame(maxWidth: .infinity, alignment: .topLeading)

                            LintAISuggestionsBentoCard(
                                aiStore: aiStore,
                                onRunAIScan: runAIScan
                            )
                            .frame(maxWidth: .infinity, alignment: .topLeading)
                        }
                    }
                    .padding(DesignTokens.Spacing.standardPadding)
                }
            } else {
                VStack(spacing: 0) {
                    // 选项卡切换
                    Picker("", selection: $selectedTab) {
                        Text(L10n.Lint.title).tag(0)
                        Text(L10n.Lint.aiSuggestions).tag(1)
                    }
                    .labelsHidden()
                    .segmentedPickerStyleIfAvailable()
                    .padding(.horizontal, DesignTokens.Spacing.huge)
                    .padding(.vertical, DesignTokens.Spacing.tiny)
                    .background(.ultraThinMaterial.opacity(DesignTokens.Opacity.shadow))
                    .clipShape(RoundedRectangle(cornerRadius: DesignTokens.Spacing.smallRadius))
                    .padding(.horizontal, DesignTokens.Spacing.standardPadding)

                    // 内容区
                    Group {
                        if selectedTab == 0 {
                            LintHealthCheckSection(
                                aiStore: aiStore,
                                healthColor: healthColor,
                                onRun: runLint
                            )
                        } else {
                            LintAISuggestionsPanel(aiStore: aiStore)
                        }
                    }
                    .frame(maxHeight: .infinity)
                }
            }
        }
        .appToolbarBackgroundHidden()
        .appSubPageToolbar(title: isWideCanvas ? L10n.Lint.title : (selectedTab == 0 ? L10n.Lint.title : L10n.Lint.aiSuggestions)) {
            if !isWideCanvas {
                toolbarActionButton(
                    title: isRunning || aiStore.isScanningAI ? L10n.Lint.scanning : (selectedTab == 0 ? L10n.Lint.runCheck : L10n.Lint.runAIScan),
                    icon: selectedTab == 0 ? DesignTokens.Icons.healthCheck : DesignTokens.Icons.sparkles,
                    tint: buttonGradient,
                    isLoading: isRunning || aiStore.isScanningAI,
                    action: {
                        if selectedTab == 0 { runLint() } else { runAIScan() }
                    }
                )
            }
        }
    }

    private func toolbarActionButton(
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
            HStack(spacing: DesignTokens.Spacing.tightPadding) {
                if isLoading {
                    ProgressView()
                        .controlSize(.small)
                } else {
                    Image(systemName: icon)
                        .font(.system(size: DesignTokens.Typography.subheadlineFontSize))
                }
                Text(title)
            }
            .font(.footnote.bold())
            .foregroundStyle(tint)
            .padding(.horizontal, DesignTokens.Spacing.small)
        }
        .buttonStyle(.plain)
        .disabled(isLoading)
    }

    private func runLint() {
        isRunning = true
        Task {
            // 模拟扫描耗时，增加视觉反馈
            let lintFeedbackDelayNs: UInt64 = 800_000_000
            try? await Task.sleep(nanoseconds: lintFeedbackDelayNs)
            await aiStore.runLint()
            await MainActor.run {
                isRunning = false
                HapticFeedback.shared.trigger(.success)
                toastManager.show(type: .success, message: L10n.Lint.scanComplete)
            }
        }
    }

    private func runAIScan() {
        guard aiStore.isLLMReady else {
            HapticFeedback.shared.trigger(.error)
            toastManager.show(type: .error, message: L10n.Lint.aiDisabledHint)
            return
        }

        Task {
            await aiStore.runAIScan()
            await MainActor.run {
                HapticFeedback.shared.trigger(.success)
                toastManager.show(type: .success, message: L10n.Lint.aiScanComplete)
            }
        }
    }
}
