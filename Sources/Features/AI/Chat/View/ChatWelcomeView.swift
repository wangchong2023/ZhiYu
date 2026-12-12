//
//  ChatWelcomeView.swift
//  ZhiYu
//
//  Created by Antigravity on 2026/05/23.
//  Copyright © 2026 WangChong. All rights reserved.
//
//  系统层级：[L3] 表现层
//  核心职责：构建 ChatWelcome 界面的 UI 视图层组件。
//
import SwiftUI
import Dependencies
import UFPDesignSystem

struct ChatWelcomeView<Composer: View>: View {
    let isSheet: Bool
    @Environment(ChatCoordinator.self) var coordinator
    @Environment(AppStore.self) var store
    @Environment(\.isWideCanvas) private var isWideCanvas
    @Dependency(\.promptService) private var promptService

    let onSelect: ((String) -> Void)?
    private let composer: () -> Composer

    init(
        isSheet: Bool = false,
        onSelect: ((String) -> Void)? = nil,
        @ViewBuilder composer: @escaping () -> Composer = { EmptyView() }
    ) {
        self.onSelect = onSelect
        self.isSheet = isSheet
        self.composer = composer
    }

    var body: some View {
        VStack(spacing: isSheet ? DesignTokens.Spacing.medium : DesignTokens.Spacing.small) {
            if isSheet {
                HStack {
                    Text(L10n.Chat.explorationAndPrompts)
                        .font(.headline)
                    Spacer()
                    PanelCloseButton()
                        .accessibilityLabel(L10n.Common.close)
                        .keyboardShortcut(.cancelAction)
                }
                .padding(DesignTokens.Spacing.standardPadding)
            }
            if isWideCanvas && !isSheet {
                wideCenteredHeroWelcome
            } else {
                ScrollView {
                    VStack(alignment: .leading, spacing: DesignTokens.Spacing.wide) {
                        // 1. 我的指令 (置顶)
                        SuggestionGroupView(
                            title: L10n.Chat.group.user,
                            icon: DesignTokens.Icons.pinFill,
                            queries: promptService.userShortcuts.map { $0.text },
                            onSelect: onSelect
                        )
                        
                        // 2. AI 启发 (动态生成)
                        if coordinator.isGeneratingAIQuestions {
                            HStack {
                                ProgressView().scaleEffect(DesignTokens.Animations.inlineProgressScale)
                                Text(L10n.Chat.ai.thinking).font(.caption).foregroundStyle(.appSecondary)
                            }.padding(.leading)
                        } else if !coordinator.insightfulQuestions.isEmpty {
                            SuggestionGroupView(
                                title: L10n.Chat.group.ai,
                                icon: DesignTokens.Icons.sparkles,
                                queries: coordinator.insightfulQuestions,
                                color: .appAccent,
                                onSelect: onSelect
                            )
                        }
                    }
                    .padding(.horizontal)
                    .padding(.horizontal)
                }
                .frame(maxWidth: .infinity, maxHeight: .infinity)
            }
        }
    }

    /// 宽画布居中 Hero 欢迎舞台：AI 徽标 + 上下文胶囊 + 聚合输入舱 + 智能列数紧凑提示卡
    private var wideCenteredHeroWelcome: some View {
        let shortcuts = promptService.userShortcuts.map(\.text)

        return VStack(spacing: DesignTokens.Spacing.wide) {
            wideHeroBadgeHeader

            composer()

            if !shortcuts.isEmpty {
                widePromptSection(
                    title: L10n.Chat.group.user,
                    headerIcon: DesignTokens.Icons.pinFill,
                    headerTint: .appSecondary,
                    queries: shortcuts,
                    cardIcon: DesignTokens.Icons.sparkles,
                    cardTint: .appAccent
                )
            }

            if coordinator.isGeneratingAIQuestions {
                HStack(spacing: DesignTokens.Spacing.small) {
                    ProgressView().controlSize(.small)
                    Text(L10n.Chat.ai.thinking)
                        .font(.caption)
                        .foregroundStyle(.appSecondary)
                }
            } else if !coordinator.insightfulQuestions.isEmpty {
                widePromptSection(
                    title: L10n.Chat.group.ai,
                    headerIcon: DesignTokens.Icons.sparkles,
                    headerTint: .appAccent,
                    queries: coordinator.insightfulQuestions,
                    cardIcon: DesignTokens.Icons.arrowUpRightBubble,
                    cardTint: Color.theme.purple
                )
            }
        }
        .padding(.horizontal, DesignTokens.Spacing.wide)
        .padding(.vertical, DesignTokens.Spacing.standardPadding)
        .frame(maxWidth: .infinity)
    }

    private var wideHeroBadgeHeader: some View {
        VStack(spacing: DesignTokens.Spacing.medium) {
            ZStack {
                Circle()
                    .fill(
                        LinearGradient(
                            colors: [
                                Color.appAccent.opacity(DesignTokens.Opacity.glass),
                                Color.theme.purple.opacity(DesignTokens.Opacity.subtle)
                            ],
                            startPoint: .topLeading,
                            endPoint: .bottomTrailing
                        )
                    )
                    .frame(width: DesignTokens.IconSize.xxlarge, height: DesignTokens.IconSize.xxlarge)
                Image(systemName: DesignTokens.Icons.sparkles)
                    .font(.title.weight(.semibold))
                    .foregroundStyle(
                        LinearGradient(
                            colors: [.appAccent, Color.theme.purple],
                            startPoint: .topLeading,
                            endPoint: .bottomTrailing
                        )
                    )
            }

            Text(L10n.Chat.aiAssistantName)
                .font(.title2.weight(.bold))
                .foregroundStyle(.appText)

            HStack(spacing: DesignTokens.Spacing.small) {
                Image(systemName: DesignTokens.Icons.booksVerticalFill)
                    .font(.caption)
                    .foregroundStyle(.appAccent)
                Text("\(store.pages.count) \(L10n.Vault.pageCountSuffix)")
                    .font(.caption.weight(.semibold).monospacedDigit())
                    .foregroundStyle(.appText)
            }
            .padding(.horizontal, DesignTokens.Spacing.medium)
            .padding(.vertical, DesignTokens.Spacing.tiny)
            .background(Color.appCard.opacity(DesignTokens.Opacity.prominent))
            .clipShape(Capsule())
            .overlay(
                Capsule()
                    .strokeBorder(Color.appBorder.opacity(DesignTokens.Opacity.soft), lineWidth: DesignTokens.Spacing.borderWidth)
            )
        }
    }

    private func widePromptSection(
        title: String,
        headerIcon: String,
        headerTint: Color,
        queries: [String],
        cardIcon: String,
        cardTint: Color
    ) -> some View {
        let columnCount = queries.count == FeatureConstants.WorkspaceV2.chatPromptThreeColumns
            ? FeatureConstants.WorkspaceV2.chatPromptThreeColumns
            : FeatureConstants.WorkspaceV2.tagPagesGridColumns
        let columns = Array(
            repeating: GridItem(.flexible(), spacing: DesignTokens.Spacing.medium),
            count: columnCount
        )

        return VStack(alignment: .leading, spacing: DesignTokens.Spacing.small) {
            Label(title, systemImage: headerIcon)
                .font(.caption.weight(.bold))
                .foregroundStyle(headerTint)

            LazyVGrid(columns: columns, spacing: DesignTokens.Spacing.medium) {
                ForEach(queries, id: \.self) { query in
                    widePromptCard(query: query, icon: cardIcon, tint: cardTint)
                }
            }
        }
    }

    private func widePromptCard(query: String, icon: String, tint: Color) -> some View {
        Button {
            HapticFeedback.shared.trigger(.link)
            if let onSelect {
                onSelect(query)
            } else {
                Task { await coordinator.sendMessage(query: query, pages: store.pages) }
            }
        } label: {
            HStack(spacing: DesignTokens.Spacing.small) {
                Image(systemName: icon)
                    .font(.caption.weight(.semibold))
                    .foregroundStyle(tint)
                    .frame(width: DesignTokens.IconSize.medium, height: DesignTokens.IconSize.medium)
                    .background(tint.opacity(DesignTokens.Opacity.subtle))
                    .clipShape(RoundedRectangle(cornerRadius: DesignTokens.Spacing.smallRadius, style: .continuous))

                Text(query)
                    .font(.subheadline.weight(.medium))
                    .foregroundStyle(.appText)
                    .multilineTextAlignment(.leading)
                    .lineLimit(FeatureConstants.WorkspaceV2.tagCardSummaryLineLimit)

                Spacer(minLength: DesignTokens.Spacing.atomic)

                Image(systemName: DesignTokens.Icons.arrowUpRight)
                    .font(.caption2.weight(.semibold))
                    .foregroundStyle(.appSecondary)
            }
            .padding(.horizontal, DesignTokens.Spacing.medium)
            .padding(.vertical, DesignTokens.Spacing.medium)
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
}

struct SuggestionGroupView: View {
    let title: String
    let icon: String
    let queries: [String]
    var color: Color = .appSecondary
    var onSelect: ((String) -> Void)?
    
    @Environment(ChatCoordinator.self) var coordinator
    @Environment(AppStore.self) var store

    var body: some View {
        VStack(alignment: .leading, spacing: DesignTokens.SystemSpacing.elementLarge) {
            // 标题现在支持点击直接触发“总体探索”
            Button(action: {
                HapticFeedback.shared.trigger(.link)
                let query = L10n.Chat.deepExplorePrompt(title)
                sendQuery(query)
            }) {
                HStack(spacing: DesignTokens.SystemSpacing.small) {
                    Image(systemName: icon).font(.caption2)
                    Text(title).font(.caption.weight(.bold))
                    Spacer()
                    Image(systemName: DesignTokens.Icons.promptLibrary)
                        .font(.system(size: DesignTokens.Metrics.heroValueSize * FeatureConstants.ChatWelcome.iconFontScale))
                        .opacity(DesignTokens.Opacity.soft)
                }
                .foregroundStyle(color)
                .padding(.leading, DesignTokens.Spacing.tiny)
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            
            ForEach(queries, id: \.self) { query in
                Button(action: { 
                    HapticFeedback.shared.trigger(.link)
                    sendQuery(query)
                }) {
                    HStack {
                        Text(query).font(.subheadline).foregroundStyle(.appText).multilineTextAlignment(.leading)
                        Spacer()
                        Image(systemName: DesignTokens.Icons.arrowUpRight).font(.caption2).foregroundStyle(.appAccent.opacity(DesignTokens.Opacity.overlay))
                    }
                    .padding()
                    .appCardClip(cornerRadius: DesignTokens.Spacing.standardRadius)
                    .overlayStroke(borderColor: Color.appBorder.opacity(DesignTokens.Colors.Opacity.disabledOpacity))
                }
                .buttonStyle(.plain)
            }
        }
    }

    /// 发送追问查询（消除重复的 Task + coordinator.sendMessage 链）
    private func sendQuery(_ query: String) {
        if let onSelect {
            onSelect(query)
            return
        }
        Task { await coordinator.sendMessage(query: query, pages: store.pages) }
    }
}
