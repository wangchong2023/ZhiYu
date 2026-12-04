//
//  ChatView+Inspector.swift
//  ZhiYu
//
//  Created by Antigravity on 2026/12/04.
//  Copyright © 2026 WangChong. All rights reserved.
//
//  系统层级：[L3] 表现层
//  核心职责：提供 ChatViewContent 的宽画布会话历史抽屉与右侧上下文检查器扩展。
//

import SwiftUI
import UFPCore
import Dependencies
import UFPDesignSystem

extension ChatViewContent {
    // MARK: - macOS 右侧上下文检查器（去重：空态展示知识库卡片上下文，对话中展示快捷指令与引用来源）

    var macContextInspectorPane: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: DesignTokens.Spacing.large) {
                if !coordinator.chatHistory.isEmpty {
                    macShortcutsSection
                    Divider()
                }
                macCitedPagesSection
            }
            .padding(DesignTokens.Spacing.standardPadding)
        }
    }

    var macShortcutsSection: some View {
        VStack(alignment: .leading, spacing: DesignTokens.Spacing.small) {
            HStack {
                Label(L10n.AI.Prompt.workshop.shortcuts.title, systemImage: DesignTokens.Icons.pinFill)
                    .font(.subheadline.bold())
                    .foregroundStyle(.appText)
                Spacer()
                Button {
                    showPromptWorkshop = true
                } label: {
                    Image(systemName: DesignTokens.Icons.promptLibrary)
                        .foregroundStyle(.appAccent)
                }
                .buttonStyle(.plain)
            }

            ForEach(promptService.userShortcuts) { item in
                Button {
                    sendQuestion(item.text)
                } label: {
                    HStack(spacing: DesignTokens.Spacing.small) {
                        Text(item.text)
                            .font(.caption)
                            .foregroundStyle(.appText)
                            .lineLimit(2)
                            .multilineTextAlignment(.leading)
                        Spacer()
                        Image(systemName: DesignTokens.Icons.send)
                            .font(.caption)
                            .foregroundStyle(.appAccent)
                    }
                    .padding(DesignTokens.Spacing.small)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .background(Color.appCard)
                    .clipShape(RoundedRectangle(cornerRadius: DesignTokens.Spacing.smallRadius))
                }
                .buttonStyle(.plain)
                .disabled(coordinator.isProcessing)
            }
        }
    }

    /// 宽画布左侧可折叠会话轮次索引抽屉（macOS / iPadOS 横屏）
    var wideChatHistoryDrawer: some View {
        let userTurns = coordinator.chatHistory.filter { $0.role == .user }
        return VStack(spacing: .zero) {
            HStack {
                Text(L10n.AI.LLM.messages)
                    .font(.headline)
                    .foregroundStyle(.appText)
                Spacer()
                Button {
                    coordinator.showClearConfirmation = true
                } label: {
                    Image(systemName: DesignTokens.Icons.delete)
                        .foregroundStyle(coordinator.chatHistory.isEmpty ? .appSecondary.opacity(DesignTokens.Opacity.disabled) : .red)
                }
                .buttonStyle(.plain)
                .disabled(coordinator.chatHistory.isEmpty)
            }
            .padding(.horizontal, DesignTokens.Spacing.standardPadding)
            .padding(.vertical, DesignTokens.Spacing.medium)

            Divider()

            if userTurns.isEmpty {
                Spacer()
                Text(L10n.Common.Empty.noData)
                    .font(.caption)
                    .foregroundStyle(.appSecondary)
                Spacer()
            } else {
                ScrollView {
                    LazyVStack(spacing: DesignTokens.Spacing.small) {
                        ForEach(userTurns) { message in
                            Button {
                                scrollTargetMessageID = message.id
                            } label: {
                                Text(message.content)
                                    .font(.caption.weight(.medium))
                                    .foregroundStyle(.appText)
                                    .lineLimit(2)
                                    .frame(maxWidth: .infinity, alignment: .leading)
                                    .padding(DesignTokens.Spacing.small)
                                    .background(Color.appCard.opacity(DesignTokens.Opacity.prominent))
                                    .clipShape(RoundedRectangle(cornerRadius: DesignTokens.Spacing.smallRadius))
                            }
                            .buttonStyle(.plain)
                        }
                    }
                    .padding(DesignTokens.Spacing.medium)
                }
            }
        }
    }

    var macCitedPagesSection: some View {
        let citedIDs = coordinator.chatHistory.flatMap(\.relatedPageIDs)
        var seen = Set<UUID>()
        let uniquePages: [KnowledgePage] = citedIDs.compactMap { id in
            guard seen.insert(id).inserted else { return nil }
            return store.pages.first { $0.id == id }
        }
        let basePages = uniquePages.isEmpty
            ? Array(store.pages.prefix(DesignTokens.Metrics.maxRecentItems))
            : uniquePages
        let trimmedFilter = contextFilterText.trimmingCharacters(in: .whitespacesAndNewlines)
        let displayPages = trimmedFilter.isEmpty
            ? basePages
            : store.pages.filter { $0.title.localizedCaseInsensitiveContains(trimmedFilter) }
        let sectionTitle = uniquePages.isEmpty
            ? L10n.Common.Sidebar.pageList
            : L10n.Chat.referencesCollapsed
        let sectionIcon = uniquePages.isEmpty
            ? DesignTokens.Icons.booksVerticalFill
            : DesignTokens.Icons.link

        return VStack(alignment: .leading, spacing: DesignTokens.Spacing.small) {
            HStack {
                Label(sectionTitle, systemImage: sectionIcon)
                    .font(.subheadline.bold())
                    .foregroundStyle(.appText)
                Spacer()
                Text("\(displayPages.count)")
                    .font(.caption2.weight(.semibold).monospacedDigit())
                    .foregroundStyle(.appSecondary)
                    .padding(.horizontal, DesignTokens.Spacing.small)
                    .padding(.vertical, DesignTokens.Spacing.atomic)
                    .background(Color.appCard.opacity(DesignTokens.Opacity.prominent))
                    .clipShape(Capsule())
            }

            HStack(spacing: DesignTokens.Spacing.small) {
                Image(systemName: DesignTokens.Icons.search)
                    .font(.caption)
                    .foregroundStyle(.appSecondary)
                TextField(L10n.Search.base, text: $contextFilterText)
                    .textFieldStyle(.plain)
                    .font(.caption)
                if !contextFilterText.isEmpty {
                    Button { contextFilterText = "" } label: {
                        ClearSearchButton()
                    }
                    .buttonStyle(.plain)
                }
            }
            .padding(.horizontal, DesignTokens.Spacing.small)
            .padding(.vertical, DesignTokens.Spacing.tightPadding)
            .background(Color.appCard.opacity(DesignTokens.Opacity.dim))
            .clipShape(RoundedRectangle(cornerRadius: DesignTokens.Spacing.smallRadius, style: .continuous))

            ForEach(displayPages) { page in
                HStack(spacing: DesignTokens.Spacing.tiny) {
                    Button {
                        router.sidebarSelection = .page(page.id)
                        router.selectedTab = .knowledge
                    } label: {
                        HStack(spacing: DesignTokens.Spacing.small) {
                            Image(systemName: page.displayIcon)
                                .font(.caption)
                                .foregroundStyle(page.pageType.color)
                            Text(page.title)
                                .font(.caption.weight(.medium))
                                .foregroundStyle(.appText)
                                .lineLimit(1)
                            Spacer()
                        }
                        .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)

                    let isCitationHovered = hoveredCitationPageID == page.id
                    Button {
                        insertPageCitationToInput(page)
                    } label: {
                        Image(systemName: DesignTokens.Icons.plus)
                            .font(.caption2.weight(.semibold))
                            .foregroundStyle(isCitationHovered ? Color.theme.white : .appSecondary)
                            .frame(width: DesignTokens.IconSize.medium, height: DesignTokens.IconSize.medium)
                            .background(isCitationHovered ? Color.appAccent : Color.appBackground.opacity(DesignTokens.Opacity.medium))
                            .clipShape(Circle())
                    }
                    .buttonStyle(.plain)
                    .onHoverIfAvailable { hovering in
                        hoveredCitationPageID = hovering ? page.id : (hoveredCitationPageID == page.id ? nil : hoveredCitationPageID)
                    }
                }
                .padding(DesignTokens.Spacing.small)
                .frame(maxWidth: .infinity, alignment: .leading)
                .background(Color.appCard)
                .clipShape(RoundedRectangle(cornerRadius: DesignTokens.Spacing.smallRadius))
            }
        }
    }

    func insertPageCitationToInput(_ page: KnowledgePage) {
        let citation = "[\(page.title)] "
        if !coordinator.inputText.contains(citation) {
            coordinator.inputText += citation
        }
        isInputFocused = true
    }
}
