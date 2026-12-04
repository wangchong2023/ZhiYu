//
//  ChatView.swift
//  ZhiYu
//
//  Created by Antigravity on 2026/05/23.
//  Copyright © 2026 WangChong. All rights reserved.
//
//  系统层级：[L3] 表现层
//  核心职责：构建 Chat 界面的 UI 视图层组件。
//
import SwiftUI
import Dependencies
#if canImport(WebKit)
import WebKit
import UFPDesignSystem
#endif

// MARK: - 导航入口
struct ChatView: View {
    @Binding var selectedTab: AppTab
    var body: some View {
        ChatViewContent(selectedTab: $selectedTab)
    }
}

// MARK: - ChatView UI 常量
private enum UIConstants {
    static let streamingBubbleIconSize: CGFloat = DesignTokens.Metrics.chatStreamingBubbleIconSize
    static let stopButtonFontSize: CGFloat = DesignTokens.SystemFontSize.microLarge
}

// MARK: - 视图核心
struct ChatViewContent: View {
    @Environment(AppStore.self) var store
    @Environment(Router.self) var router
    @Environment(\.openWindow) private var openWindow
    @EnvironmentObject var llmService: LLMService
    @Dependency(\.promptService) private var promptService
    @Dependency(\.taskCenter) private var taskCenter
    @Dependency(\.shareSheet) private var shareSheet: any ShareSheetProtocol
    @Binding var selectedTab: AppTab
    
    // 使用协调器管理状态与交互
    @State private var coordinator = ChatCoordinator()
    @Environment(\.interfaceIdiom) private var idiom
    @Environment(\.isWideCanvas) private var isWideCanvas
    
    @State private var selectedPrompt: String?
    @State private var showPromptWorkshop = false
    @State private var showMacContextInspector = true
    @State private var showWideHistoryDrawer = false
    @State private var scrollTargetMessageID: UUID?
    @State private var contextFilterText = ""
    @State private var hoveredCitationPageID: UUID?
    @FocusState private var isInputFocused: Bool

    var body: some View {
        ZStack {
            PageBackgroundView(accentColor: .appAccent)
                .ignoresSafeArea()

            HStack(spacing: .zero) {
                if isWideCanvas && showWideHistoryDrawer {
                    wideChatHistoryDrawer
                        .frame(width: FeatureConstants.WorkspaceV2.knowledgeListDefaultWidth)
                        .transition(.move(edge: .leading).combined(with: .opacity))
                    Divider()
                }

                if isWideCanvas && coordinator.chatHistory.isEmpty && !coordinator.isProcessing {
                    wideEmptyFocusStage
                } else {
                    VStack(spacing: 0) {
                        chatMessageList

                        chatInputBar
                            .appDesktopReadableWidth(DesignTokens.Metrics.macReadableContentWidth)
                    }
                }
            }
        }
        .appTabToolbar(title: "") {
            HStack(spacing: DesignTokens.Spacing.small) {
                if isWideCanvas {
                    Button {
                        withAnimation(.appStandard) { showWideHistoryDrawer.toggle() }
                    } label: {
                        Image(systemName: DesignTokens.Icons.history)
                    }
                    .appToolbarButtonStyle()

                    Button {
                        withAnimation(.appStandard) { showMacContextInspector.toggle() }
                    } label: {
                        Image(systemName: DesignTokens.Icons.sidebarToggle)
                            .scaleEffect(x: -1, y: 1)
                    }
                    .appToolbarButtonStyle()
                }
                chatMenu
            }
        }
        .inspector(isPresented: Binding(
            get: { isWideCanvas && showMacContextInspector },
            set: { showMacContextInspector = $0 }
        )) {
            macContextInspectorPane
                .inspectorColumnWidth(
                    min: DesignTokens.Metrics.macSidebarWidth,
                    ideal: DesignTokens.Metrics.snapshotSidebarWidth,
                    max: DesignTokens.Spacing.Sidebar.popoverDefaultWidth
                )
        }
        .onReceive(NotificationCenter.default.publisher(for: .toggleInspector)) { _ in
            if isWideCanvas {
                withAnimation(.appStandard) { showMacContextInspector.toggle() }
            }
        }
        .onChange(of: coordinator.exportURL?.id) { _, newID in
            // 导出完成后通过 L0 ShareSheetProtocol 拉起系统分享面板（平台差异由 Platforms 层服务实现）
            guard newID != nil, let url = coordinator.exportURL?.url else { return }
            Task {
                await shareSheet.presentShareSheet(items: [url])
                coordinator.exportURL = nil
            }
        }
        .alert(L10n.Common.error, isPresented: $coordinator.showError) {
            Button(L10n.Common.ok) { coordinator.showError = false }
        } message: {
            Text(coordinator.errorMessage ?? "")
        }
        .alertLLMNotConfigured(isPresented: $coordinator.showLLMAlert) {
            presentAISettings(router: router, idiom: idiom, openWindow: openWindow)
        }
        .confirmationDialog(
            L10n.Chat.clearHistoryConfirmTitle,
            isPresented: $coordinator.showClearConfirmation,
            titleVisibility: .visible
        ) {
            Button(L10n.Common.delete, role: .destructive) {
                coordinator.clearChatHistory()
            }
            Button(L10n.Common.cancel, role: .cancel) { }
        } message: {
            Text(L10n.Chat.clearHistoryConfirmMessage)
        }        .task {
            await coordinator.loadInsightfulQuestions(pages: store.pages)
            
            // MARK: - [Cold Start Aha Moment] 自动识别并投递向导提问 Prompt
            if let prompt = router.pendingInitialChatPrompt, !prompt.isEmpty {
                // 立即清空，确保该 Prompt 在整个生命周期中仅被单次且安全消费
                router.pendingInitialChatPrompt = nil
                
                await coordinator.sendMessage(query: prompt, pages: store.pages)
            }
        }
        .appToolbarBackgroundHidden()
    }
    
    @ViewBuilder
    private var chatMenu: some View {
        if idiom != .watch {
            Menu {
                Group {
                    Section {
                        Button("\(coordinator.chatHistory.count) \(L10n.AI.LLM.messages)", systemImage: DesignTokens.Icons.chatBubble) { }
                            .disabled(true)

                        Button(L10n.AI.LLM.clearHistory, systemImage: DesignTokens.Icons.delete, role: .destructive) {
                            coordinator.showClearConfirmation = true
                        }
                    }

                    Section {
                        Button {
                            showPromptWorkshop = true
                        } label: {
                            Label(L10n.Settings.promptSettings, systemImage: DesignTokens.Icons.promptLibrary)
                        }
                    }

                    if !coordinator.chatHistory.isEmpty {
                        Section(L10n.Chat.exportConversation) {
                            Button(
                                coordinator.isSelectionMode ? L10n.Common.done : L10n.Chat.selectToExport,
                                systemImage: coordinator.isSelectionMode ? DesignTokens.Icons.checkCircle : DesignTokens.Icons.checklist
                            ) {
                                coordinator.toggleSelectionMode()
                            }

                            Button(
                                coordinator.isSelectionMode && !coordinator.selectedMessageIDs.isEmpty ? L10n.Chat.exportSelectedPDF : L10n.Chat.exportPDF,
                                systemImage: DesignTokens.Icons.docRichtext
                            ) {
                                Task { await coordinator.exportChat() }
                            }
                        }
                    }
                }
                .labelStyle(.titleAndIcon)
            } label: {
                Image(systemName: DesignTokens.Icons.more)
                    .font(.callout.weight(.bold))
                    .foregroundStyle(.appSecondary)
                    .appToolbarItemStandardFrame()
            }
            .appToolbarButtonStyle()
        }
    }
    
    /// 宽画布空态垂直居中焦点舞台：Hero + 聚合悬浮输入舱 + 紧凑提示卡
    private var wideEmptyFocusStage: some View {
        GeometryReader { proxy in
            ScrollView {
                VStack {
                    Spacer(minLength: DesignTokens.Spacing.standardPadding)
                    ChatWelcomeView(composer: {
                        chatInputBar
                    })
                    .environment(coordinator)
                    .frame(maxWidth: DesignTokens.Metrics.macReadableContentWidth)
                    Spacer(minLength: DesignTokens.Spacing.standardPadding)
                }
                .frame(maxWidth: .infinity, minHeight: proxy.size.height)
            }
            .scrollIndicators(.hidden)
        }
        .accessibilityIdentifier("ChatMessage_List")
    }

    private var chatMessageList: some View {
        ScrollViewReader { proxy in
            ScrollView {
                LazyVStack(spacing: DesignTokens.Spacing.medium) {
                    if coordinator.chatHistory.isEmpty && !coordinator.isProcessing {
                        ChatWelcomeView()
                            .environment(coordinator)
                    } else {
                        ForEach(coordinator.chatHistory) { message in
                            messageRow(for: message)
                        }
                        if coordinator.isProcessing {
                            streamingBubble.id("processing")
                        } else {
                            // 当非生成状态且有后续预测追问时，在此处渲染追问按钮气泡
                            predictedQuestionsView
                        }
                    }
                }
                .padding(.horizontal, DesignTokens.Spacing.tiny)
                .padding(.bottom, DesignTokens.Spacing.standardPadding)
                .appDesktopReadableWidth(DesignTokens.Metrics.macReadableContentWidth)
            }
            .scrollIndicators(.hidden)
            // 绑定测试标识符，便于自动化 UI 冒烟测试快速抓取
            .accessibilityIdentifier("ChatMessage_List")
            .onAppear {
                if let lastID = coordinator.chatHistory.last?.id {
                    proxy.scrollTo(lastID, anchor: .bottom)
                }
            }
            .onChange(of: coordinator.chatHistory.count) { _, _ in
                if let lastID = coordinator.chatHistory.last?.id {
                    withAnimation(.appFast) {
                        proxy.scrollTo(lastID, anchor: .bottom)
                    }
                }
            }
            .onChange(of: coordinator.streamingContent) { _, _ in
                // 在流式文本输入增长时，平滑滚动至焦点气泡，利用 easeOut 阻尼有效消除视图震颤
                withAnimation(.appFast) {
                    proxy.scrollTo("processing", anchor: .bottom)
                }
            }
            .onChange(of: coordinator.isProcessing) { _, isProcessing in
                if isProcessing {
                    // 开始生成时，将视图焦点以弹性动画推至处理气泡
                    withAnimation(.appStandard) {
                        proxy.scrollTo("processing", anchor: .bottom)
                    }
                }
            }
            .onChange(of: scrollTargetMessageID) { _, targetID in
                if let targetID {
                    withAnimation(.appStandard) {
                        proxy.scrollTo(targetID, anchor: .top)
                    }
                    scrollTargetMessageID = nil
                }
            }
        }
    }
    
    @ViewBuilder
    private func messageRow(for message: ChatMessage) -> some View {
        let isLastAssistant = message.role == .assistant && coordinator.chatHistory.last?.id == message.id && !coordinator.isProcessing
        ChatBubbleView(
            message: message, 
            pages: store.pages, 
            selectedTab: $selectedTab,
            isSelectionMode: coordinator.isSelectionMode,
            isSelected: coordinator.selectedMessageIDs.contains(message.id),
            onRegenerate: isLastAssistant ? {
                Task {
                    await coordinator.regenerateLastMessage(pages: store.pages)
                }
            } : nil,
            predictedQuestions: isLastAssistant ? coordinator.predictedQuestions : [],
            onSelectQuestion: { question in
                sendQuestion(question)
            }
        )
        .id(message.id)
        .overlay {
            if coordinator.isSelectionMode {
                Color.clear
                    .contentShape(Rectangle())
                    .onTapGesture {
                        coordinator.toggleMessageSelection(message.id)
                    }
            }
        }
    }
    
    private var streamingBubble: some View {
        HStack(alignment: .top, spacing: DesignTokens.Spacing.tightPadding) {
            Image(systemName: DesignTokens.Icons.thinking)
                .font(DesignTokens.Typography.secondaryFont)
                .foregroundStyle(.appAccent)
                .frame(width: UIConstants.streamingBubbleIconSize, height: UIConstants.streamingBubbleIconSize)
                .background(Color.appAccent.opacity(DesignTokens.SystemOpacity.glass))
                .clipShape(Circle())
            
            VStack(alignment: .leading, spacing: DesignTokens.SystemSpacing.small) {
                if coordinator.streamingContent.isEmpty {
                    // 获取当前活跃任务的阶段
                    let stage = taskCenter.currentRunningStage
                    
                    AppAILoadingSkeleton(stage: stage)
                        .frame(maxWidth: .infinity, alignment: .leading)
                } else {
                    MarkdownRendererView(content: coordinator.streamingContent, isPrivate: false, onLinkTap: { _ in }, isCompact: true)
                        .padding(DesignTokens.Spacing.medium)
                        .appCardClip(cornerRadius: DesignTokens.Spacing.mediumRadius)
                }
                
                // 一键中断(Stop)生成按钮
                Button(action: {
                    // 主动调用协调器取消当前的流式大模型请求
                    coordinator.cancelCurrentRequest()
                    // 触发系统的选择触觉反馈，提升交互感知
                    HapticFeedback.shared.trigger(.selection)
                }) {
                    HStack(spacing: DesignTokens.Spacing.atomic) {
                        Image(systemName: DesignTokens.Icons.stopFill)
                            .font(.system(size: UIConstants.stopButtonFontSize, weight: .bold)) // Dynamic Type
                        Text(L10n.Common.cancel)
                            .font(.system(size: UIConstants.stopButtonFontSize, weight: .semibold)) // Dynamic Type
                    }
                    .padding(.horizontal, DesignTokens.Spacing.Chip.horizontalPadding)
                    .padding(.vertical, DesignTokens.Spacing.atomic)
                    .foregroundStyle(Color.theme.red)
                    .background(Color.theme.red.opacity(DesignTokens.Opacity.glass))
                    .clipShape(Capsule())
                }
                .buttonStyle(.plain)
                .padding(.top, DesignTokens.Spacing.tiny)
            }
            Spacer(minLength: DesignTokens.ComponentSpacing.iconStandard)
        }
    }
    
    private var chatInputBar: some View {
        VStack(spacing: 0) {
            if !isWideCanvas {
                Divider()
            }
            HStack(alignment: .center, spacing: DesignTokens.Spacing.medium) {
                Button(action: { coordinator.showPrompts.toggle() }) {
                    Image(systemName: DesignTokens.Icons.promptLibrary).font(.title3)
                        .foregroundStyle(coordinator.isProcessing ? .appSecondary.opacity(DesignTokens.Opacity.disabled) : .appAccent)
                        .frame(width: DesignSystem.Action.buttonHeight, height: DesignSystem.Action.buttonHeight)
                        .background(Color.appBackground.opacity(DesignTokens.Opacity.medium)).clipShape(Circle())
                }
                .buttonStyle(.plain).disabled(coordinator.isProcessing)
                
                TextField(coordinator.isProcessing ? L10n.Chat.aiRunning : L10n.Chat.inputPlaceholder, text: $coordinator.inputText)
                    .font(.subheadline).focused($isInputFocused)
                    .foregroundStyle(coordinator.isProcessing ? .appSecondary : .appText).textFieldStyle(.plain)
                    .disabled(coordinator.isProcessing).submitLabel(.send)
                    // 绑定测试标识符，便于自动化 UI 冒烟测试智能装填问答 Prompt
                    .accessibilityIdentifier("ChatInput_TextField")
                    .onSubmit { if canSend { Task { await coordinator.sendMessage(pages: store.pages) } } }
                
                Button { 
                    if coordinator.isProcessing { coordinator.cancelCurrentRequest() } else { HapticFeedback.shared.trigger(.selection); Task { await coordinator.sendMessage(pages: store.pages) } }
                } label: {
                    Image(systemName: coordinator.isProcessing ? DesignTokens.Icons.stop : DesignTokens.Icons.send)
                        .font(.title2).foregroundStyle(coordinator.isProcessing ? Color.theme.red : (canSend ? .appAccent : .appSecondary))
                        .symbolEffect(.bounce, value: coordinator.isProcessing)
                        .frame(width: DesignSystem.Action.inputBarHeight, height: DesignSystem.Action.inputBarHeight)
                }
                .buttonStyle(.plain)
                // 绑定测试标识符，便于自动化 UI 冒烟测试一键触发或物理取消 RAG 对话流
                .accessibilityIdentifier("ChatSend_Button")
                .disabled(!canSend && !coordinator.isProcessing)
            }
            .padding(.horizontal, DesignTokens.Spacing.standardPadding)
            .padding(.vertical, isWideCanvas ? DesignTokens.Spacing.small : DesignTokens.Spacing.tightPadding)
            .background(
                coordinator.isProcessing
                    ? Color.appCard.opacity(DesignTokens.Opacity.soft)
                    : Color.appCard.opacity(isWideCanvas ? DesignTokens.Opacity.prominent : DesignTokens.Opacity.solid)
            )
            .clipShape(RoundedRectangle(cornerRadius: isWideCanvas ? DesignTokens.Metrics.dashboardRadius : 0, style: .continuous))
            .overlay(
                RoundedRectangle(cornerRadius: isWideCanvas ? DesignTokens.Metrics.dashboardRadius : 0, style: .continuous)
                    .strokeBorder(
                        isWideCanvas
                            ? (isInputFocused ? Color.appAccent.opacity(DesignTokens.Opacity.soft) : Color.appBorder.opacity(DesignTokens.Opacity.soft))
                            : Color.clear,
                        lineWidth: DesignTokens.Spacing.borderWidth
                    )
            )
            .shadow(
                color: isWideCanvas ? Color.theme.black.opacity(DesignTokens.Opacity.faint) : .clear,
                radius: DesignTokens.Spacing.medium,
                x: 0,
                y: DesignTokens.Spacing.tiny
            )
            .padding(.horizontal, isWideCanvas ? DesignTokens.Spacing.standardPadding : 0)
            .padding(.bottom, isWideCanvas && !coordinator.chatHistory.isEmpty ? DesignTokens.Spacing.standardPadding : 0)
            .appAdaptiveSheet(isPresented: $coordinator.showPrompts, onDismiss: {
                guard let query = selectedPrompt else { return }
                selectedPrompt = nil
                sendQuestion(query)
            }) {
                AppSheetContainer(title: L10n.Chat.explorationAndPrompts, mode: .inspector()) {
                    ChatWelcomeView { query in
                        selectedPrompt = query
                        coordinator.showPrompts = false
                    }
                    .environment(coordinator)
                }
            }
            .appAdaptiveSheet(isPresented: $showPromptWorkshop, preset: .standard) {
                AppSheetContainer(title: L10n.AI.Prompt.Factory.title, mode: .inspector()) {
                    PromptWorkshopView()
                }
            }
        }
    }
    
    private var canSend: Bool {
        !coordinator.inputText.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty && !coordinator.isProcessing
    }

    // MARK: - macOS 右侧上下文检查器（去重：空态展示知识库卡片上下文，对话中展示快捷指令与引用来源）

    private var macContextInspectorPane: some View {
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

    private var macShortcutsSection: some View {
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
    private var wideChatHistoryDrawer: some View {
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

    private var macCitedPagesSection: some View {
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

    private func insertPageCitationToInput(_ page: KnowledgePage) {
        let citation = "[\(page.title)] "
        if !coordinator.inputText.contains(citation) {
            coordinator.inputText += citation
        }
        isInputFocused = true
    }

    /// 渲染根据上下文预测的用户后续可能追问的气泡按钮列表
    private var predictedQuestionsView: some View {
        Group {
            if !coordinator.isProcessing,
               let lastMessage = coordinator.chatHistory.last,
               lastMessage.role == .assistant,
               !coordinator.predictedQuestions.isEmpty {
                VStack(alignment: .leading, spacing: DesignTokens.Spacing.tiny) {
                    ScrollView(.horizontal, showsIndicators: false) {
                        HStack(spacing: DesignTokens.Spacing.tightPadding) {
                            ForEach(coordinator.predictedQuestions, id: \.self) { question in
                                Button(action: {
                                    // 触发系统的轻微选择触感反馈
                                    HapticFeedback.shared.trigger(.selection)
                                    sendQuestion(question)
                                }) {
                                    HStack(spacing: DesignTokens.Spacing.tiny) {
                                        Image(systemName: DesignTokens.Icons.arrowUpRightBubble)
                                            .font(.caption)
                                            .foregroundStyle(.appAccent)
                                        Text(question)
                                            .font(.system(size: DesignTokens.Typography.captionFontSize, weight: .medium))
                                            .foregroundStyle(.appText)
                                    }
                                    .padding(.horizontal, DesignTokens.Spacing.standardPadding)
                                    .padding(.vertical, DesignTokens.Spacing.Chip.horizontalPadding)
                                    .appCardClip(cornerRadius: DesignTokens.Spacing.standardRadius, backgroundOpacity: DesignTokens.Opacity.glass)
                                    .overlayStroke()
                                }
                                .buttonStyle(.plain)
                            }
                        }
                        .padding(.horizontal, DesignTokens.Spacing.standardPadding)
                    }
                    .transition(.opacity.combined(with: .move(edge: .top)))
                }
                .padding(.vertical, DesignTokens.Spacing.tiny)
            }
        }
    }

    /// 发送追问问题（消除重复的 Task + coordinator.sendMessage 链）
    private func sendQuestion(_ question: String) {
        Task {
            await coordinator.sendMessage(query: question, pages: store.pages)
        }
    }
}
