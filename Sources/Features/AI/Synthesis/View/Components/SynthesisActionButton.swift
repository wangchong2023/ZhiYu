//
//  SynthesisActionButton.swift
//  ZhiYu
//
//  Created by Antigravity on 2026/05/23.
//  Copyright © 2026 WangChong. All rights reserved.
//
//  系统层级：[L3] 表现层
//  核心职责：AI 合成实验室：摘要、思维导图、测验、报告生成。
//
import SwiftUI
import Dependencies
import UFPDesignSystem

/// 合成操作卡片视觉样式
enum SynthesisActionStyle {
    /// 紧凑网格瓷砖（iOS / 窄屏默认）
    case gridTile
    /// 桌面宽屏工作室卡片（3×2 网格，含图标、标题、说明与快捷定制入口）
    case studioCard
    /// 桌面分栏顶部紧凑操作条（已有合成文档时释放阅读区空间）
    case compactStrip
}

/// 合成操作启动按钮组件
/// 负责单个合成任务（如思维导图生成）的触发逻辑、前置校验、生成进度展示及超限状态控制
struct SynthesisActionButton: View {
    @Dependency(\.toastService) private var toastManager
    let type: SynthesisStore.SynthesisType
    let store: AppStore
    var style: SynthesisActionStyle = .gridTile
    @Environment(SynthesisStore.self) var synthesisStore
    
    @EnvironmentObject var llmService: LLMService
    @Binding var showNoPagesAlert: Bool
    @Binding var showLimitAlert: Bool
    @Binding var showLLMAlert: Bool
    @Binding var selectedFilterType: SynthesisStore.SynthesisType?
    @Binding var selectedDoc: SynthesisStore.SynthesisDocument?
    @Binding var showOutput: Bool
    
    @State private var showControlSheet = false
    @State private var isHoveringStudioCard = false

    /// 工作室卡片描述最大行数
    private static let descriptionLineLimit = 2

    /// 标准 spring 动画（消除重复的 .spring(response:dampingFraction:) 链）
    private static let standardSpring = Animation.spring(
        response: DesignTokens.Animation.springResponse,
        dampingFraction: DesignTokens.Animation.springDamping
    )

    var body: some View {
        let state = synthesisStore.synthesisStates[type] ?? .idle
        let currentCount = synthesisStore.synthesisResults[type]?.count ?? 0
        let isLimitReached = currentCount >= synthesisStore.maxSynthesisDocsPerType

        VStack(spacing: DesignTokens.Spacing.tightPadding) {
            Group {
                switch style {
                case .gridTile:
                    gridTileBody(state: state)
                case .studioCard:
                    studioCardBody(state: state, currentCount: currentCount)
                case .compactStrip:
                    compactStripBody(state: state)
                }
            }
            .contextMenu {
                Button {
                    performSynthesis(options: nil)
                } label: {
                    Label(L10n.AI.Status.generating, systemImage: DesignTokens.Icons.boltFill)
                }

                Button {
                    showControlSheet = true
                } label: {
                    Label(L10n.AI.Synthesis.Control.title, systemImage: DesignTokens.Icons.sliderHorizontal)
                }
            }
            .animation(Self.standardSpring, value: state)
            .animation(Self.standardSpring, value: isLimitReached)
            .appAdaptiveSheet(isPresented: $showControlSheet, preset: .standard) {
                SynthesisControlSheet(type: type) { options in
                    performSynthesis(options: options)
                }
            }

            if isLimitReached {
                Text(L10n.AI.Synthesis.limitReachedWarning)
                    .font(.system(size: DesignTokens.Typography.microFontSize, weight: .medium))
                    .foregroundStyle(Color.theme.red)
                    .transition(.opacity.combined(with: .move(edge: .top)))
            }
        }
    }

    private func gridTileBody(state: SynthesisStore.SynthesisStatus) -> some View {
        ZStack(alignment: .topTrailing) {
            Button(action: {
                HapticFeedback.shared.trigger(.selection)
                performSynthesis(options: nil)
            }) {
                VStack(spacing: DesignTokens.Spacing.tiny) {
                    ZStack {
                        Circle()
                            .fill(type.formatColor.opacity(DesignTokens.SystemOpacity.faint))
                            .frame(width: DesignTokens.Metrics.largeIconBoxSize, height: DesignTokens.Metrics.largeIconBoxSize)
                        Image(systemName: type.icon)
                            .font(.system(size: DesignTokens.Spacing.iconMedium, weight: .semibold))
                            .foregroundStyle(type.formatColor)
                            .opacity(state == .generating ? DesignTokens.Colors.Opacity.dimmedOpacity : DesignTokens.Colors.Opacity.fullOpacity)

                        if state == .generating {
                            ProgressView()
                                .scaleEffect(DesignTokens.Animation.pressScale)
                                .tint(type.formatColor)
                        }
                    }
                    Text(type.title)
                        .font(.system(size: DesignTokens.Metrics.dashboardLabelSize, weight: .bold))
                        .foregroundStyle(.appText)
                }
                .frame(maxWidth: .infinity)
                .padding(.vertical, DesignTokens.Spacing.standardPadding)
                .appMetricCardStyle(color: type.formatColor, cornerRadius: DesignTokens.Spacing.standardRadius)
            }
            .buttonStyle(AppCardButtonStyle())
            .disabled(state == .generating)

            // 🌟 右侧 NotebookLM 风格独立控制/定制按钮
            customizeButton(state: state)
                .padding(DesignTokens.Spacing.tiny)
        }
    }

    private func studioCardBody(state: SynthesisStore.SynthesisStatus, currentCount: Int) -> some View {
        Button(action: {
            HapticFeedback.shared.trigger(.selection)
            performSynthesis(options: nil)
        }) {
            VStack(alignment: .leading, spacing: DesignTokens.Spacing.medium) {
                studioCardHeader(state: state, currentCount: currentCount)

                Text(type.customPromptPlaceholder)
                    .font(.caption)
                    .foregroundStyle(.appSecondary)
                    .lineLimit(Self.descriptionLineLimit)
                    .multilineTextAlignment(.leading)
                    .frame(maxWidth: .infinity, alignment: .leading)

                HStack(spacing: DesignTokens.Spacing.tiny) {
                    Text(state == .generating ? L10n.AI.Status.generating : L10n.AI.Synthesis.Control.startSynthesis)
                        .font(.caption.weight(.semibold))
                        .foregroundStyle((isHoveringStudioCard || state == .generating) ? Color.appAccent : .appSecondary)
                    Spacer()
                    Image(systemName: DesignTokens.Icons.chevronRight)
                        .font(.caption2.weight(.bold))
                        .foregroundStyle((isHoveringStudioCard || state == .generating) ? Color.appAccent : .appSecondary.opacity(DesignTokens.Opacity.prominent))
                }
            }
            .padding(DesignTokens.Spacing.standardPadding)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(Color.appCard.opacity(isHoveringStudioCard ? DesignTokens.Opacity.prominent : DesignTokens.Opacity.dim))
            .clipShape(RoundedRectangle(cornerRadius: DesignTokens.Metrics.dashboardRadius))
            .overlay(
                RoundedRectangle(cornerRadius: DesignTokens.Metrics.dashboardRadius)
                    .strokeBorder(
                        (isHoveringStudioCard || state == .generating)
                            ? Color.appAccent.opacity(DesignTokens.Opacity.prominent)
                            : Color.appBorder.opacity(DesignTokens.Opacity.dim),
                        lineWidth: DesignTokens.SystemStroke.hairline
                    )
            )
        }
        .buttonStyle(AppCardButtonStyle())
        .disabled(state == .generating)
        .onHoverIfAvailable { isHoveringStudioCard = $0 }
        .overlay(alignment: .topTrailing) {
            customizeButton(state: state)
                .padding(DesignTokens.Spacing.standardPadding)
        }
    }

    private func studioCardHeader(state: SynthesisStore.SynthesisStatus, currentCount: Int) -> some View {
        let iconTint = (isHoveringStudioCard || state == .generating) ? Color.appAccent : .appSecondary
        return HStack(alignment: .center, spacing: DesignTokens.Spacing.medium) {
            ZStack {
                RoundedRectangle(cornerRadius: DesignTokens.Spacing.medium)
                    .fill(Color.appCard)
                    .frame(width: DesignTokens.Metrics.largeIconBoxSize, height: DesignTokens.Metrics.largeIconBoxSize)
                    .overlay(
                        RoundedRectangle(cornerRadius: DesignTokens.Spacing.medium)
                            .strokeBorder(Color.appBorder.opacity(DesignTokens.Opacity.dim), lineWidth: DesignTokens.SystemStroke.hairline)
                    )
                Image(systemName: type.icon)
                    .font(.system(size: DesignTokens.Spacing.iconMedium, weight: .semibold))
                    .foregroundStyle(iconTint)
                    .opacity(state == .generating ? DesignTokens.Colors.Opacity.dimmedOpacity : DesignTokens.Colors.Opacity.fullOpacity)

                if state == .generating {
                    ProgressView()
                        .scaleEffect(DesignTokens.Animation.pressScale)
                        .tint(Color.appAccent)
                }
            }

            VStack(alignment: .leading, spacing: DesignTokens.Spacing.tiny) {
                Text(type.title)
                    .font(.headline.weight(.semibold))
                    .foregroundStyle(.appText)
                    .lineLimit(1)
                if currentCount > 0 {
                    Text("\(currentCount)")
                        .font(.caption2.weight(.semibold).monospacedDigit())
                        .foregroundStyle(.appSecondary)
                }
            }

            Spacer(minLength: DesignTokens.IconSize.large)
        }
    }

    private func compactStripBody(state: SynthesisStore.SynthesisStatus) -> some View {
        HStack(spacing: DesignTokens.Spacing.small) {
            Button(action: {
                HapticFeedback.shared.trigger(.selection)
                performSynthesis(options: nil)
            }) {
                HStack(spacing: DesignTokens.Spacing.small) {
                    ZStack {
                        RoundedRectangle(cornerRadius: DesignTokens.Spacing.small)
                            .fill(type.formatColor.opacity(DesignTokens.SystemOpacity.faint))
                            .frame(width: DesignTokens.IconSize.large, height: DesignTokens.IconSize.large)
                        if state == .generating {
                            ProgressView()
                                .scaleEffect(DesignTokens.Animation.pressScale)
                                .tint(type.formatColor)
                        } else {
                            Image(systemName: type.icon)
                                .font(.caption.weight(.semibold))
                                .foregroundStyle(type.formatColor)
                        }
                    }

                    Text(type.title)
                        .font(.subheadline.weight(.semibold))
                        .foregroundStyle(.appText)
                        .lineLimit(1)

                    Spacer(minLength: .zero)
                }
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .disabled(state == .generating)

            customizeButton(state: state)
        }
        .padding(.horizontal, DesignTokens.Spacing.medium)
        .padding(.vertical, DesignTokens.Spacing.small)
        .frame(maxWidth: .infinity)
        .background(Color.appCard.opacity(DesignTokens.Opacity.prominent))
        .clipShape(RoundedRectangle(cornerRadius: DesignTokens.Spacing.standardRadius))
        .overlay(
            RoundedRectangle(cornerRadius: DesignTokens.Spacing.standardRadius)
                .strokeBorder(type.formatColor.opacity(DesignTokens.Opacity.glass), lineWidth: DesignTokens.SystemStroke.hairline)
        )
    }

    private func customizeButton(state: SynthesisStore.SynthesisStatus) -> some View {
        let isNeutralStyle = style == .studioCard || style == .compactStrip
        return Button {
            HapticFeedback.shared.trigger(.selection)
            showControlSheet = true
        } label: {
            Image(systemName: DesignTokens.Icons.sliderHorizontal)
                .font(.system(size: DesignTokens.Spacing.iconTiny, weight: .bold))
                .foregroundStyle(isNeutralStyle ? .appSecondary : type.formatColor)
                .padding(DesignTokens.Spacing.tightPadding)
                .background(isNeutralStyle ? Color.appCard : type.formatColor.opacity(DesignTokens.Opacity.subtle))
                .clipShape(Circle())
                .overlay(
                    Circle()
                        .strokeBorder(
                            isNeutralStyle ? Color.appBorder.opacity(DesignTokens.Opacity.dim) : Color.clear,
                            lineWidth: DesignTokens.SystemStroke.hairline
                        )
                )
        }
        .buttonStyle(.plain)
        .accessibilityLabel(L10n.AI.Synthesis.Control.title)
        .disabled(state == .generating)
    }

    private func performSynthesis(options: SynthesisControlOptions?) {
        // Pre-check: LLM Config (Key, URL, Model)
        if !llmService.isReady {
            HapticFeedback.shared.trigger(.error)
            showLLMAlert = true
            return
        }
        
        Task {
            if store.pages.isEmpty {
                await store.refresh()
            }
            
            let activePages = store.pages
            if activePages.isEmpty {
                await MainActor.run {
                    HapticFeedback.shared.trigger(.error)
                    showNoPagesAlert = true
                }
                return
            }
            
            // 自动容量管控机制：SynthesisStore 内部已实现滚动覆写最旧文档，无需在此阻断用户发起新的合成
            
            let combinedContent = activePages.map { "# \($0.title)\n\($0.content)" }.joined(separator: "\n\n---\n\n")
            let sourceIDs = activePages.map(\.id)
            
            do {
                _ = try await synthesisStore.performSynthesis(type: type, combinedContent: combinedContent, options: options ?? SynthesisControlOptions(), sourcePageIDs: sourceIDs)
                await MainActor.run {
                    HapticFeedback.shared.trigger(.success)
                    withAnimation(DesignTokens.Animations.Interaction.standardAnimation) {
                        if selectedFilterType != nil && selectedFilterType != type {
                            selectedFilterType = nil
                        }
                    }
                    toastManager.show(type: .success, message: L10n.AI.Task.statusCompleted)
                }
            } catch {
                await MainActor.run {
                    HapticFeedback.shared.trigger(.error)
                    toastManager.show(type: .error, message: error.localizedDescription)
                }
            }
        }
    }
}
