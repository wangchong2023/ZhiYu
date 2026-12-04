//
//  PageDetailView.swift
//  ZhiYu
//
//  Created by Antigravity on 2026/05/23.
//  Copyright © 2026 WangChong. All rights reserved.
//
//  系统层级：[L3] 表现层
//  核心职责：构建 PageDetail 界面的 UI 视图层组件。
//

import SwiftUI
import UFPCore
import Dependencies
import UFPDesignSystem

/// 页面详情视图
struct PageDetailView: View {
    @Dependency(\.toastService) private var toastManager
    let page: KnowledgePage
    @State private var coordinator: PageDetailCoordinator?
    var heroNamespace: Namespace.ID?
    /// 是否嵌入三栏工作台右侧（嵌入时默认折叠 Inspector 避免五栏挤压，并隐藏重复顶栏头像）
    let isEmbeddedInSplitPane: Bool
    @Environment(AppStore.self) var store
    @Environment(AIWorkflowStore.self) var aiStore
    @Environment(Router.self) var router
    @Environment(\.interfaceIdiom) private var idiom
    @State private var recommendations: [KnowledgePage] = []
    @State private var copiedUrl: String?
    @State private var showMacInspector: Bool

    @Dependency(\.pasteboard) var pasteboard: any PasteboardProtocol
    @Dependency(\.urlOpener) var urlOpener: any URLOpenerProtocol

    /// 全局注入的平台设备环境，用于大屏适配判定
    @Dependency(\.appEnvironment) private var appEnv: any AppEnvironmentProtocol

    init(
        page: KnowledgePage,
        heroNamespace: Namespace.ID? = nil,
        isEmbeddedInSplitPane: Bool = false
    ) {
        self.page = page
        self.heroNamespace = heroNamespace
        self.isEmbeddedInSplitPane = isEmbeddedInSplitPane
        self._showMacInspector = State(initialValue: !isEmbeddedInSplitPane)
    }
    
    private func pinButton(coordinator: PageDetailCoordinator) -> some View {
        Button(action: { Task { await coordinator.togglePin() } }) {
            Image(systemName: coordinator.page.isPinned ? DesignTokens.Icons.pinFill : DesignTokens.Icons.pin)
                .foregroundStyle(coordinator.page.isPinned ? Color.theme.orange : .appSecondary)
        }
        .accessibilityIdentifier("pin")
    }
    
    private func backlinksButton(coordinator: PageDetailCoordinator) -> some View {
        Button(action: {
            if idiom == .mac {
                withAnimation(.appStandard) { showMacInspector.toggle() }
            } else {
                coordinator.showBacklinks.toggle()
            }
        }) {
            HStack(spacing: DesignTokens.Spacing.tiny) {
                Image(systemName: DesignTokens.Icons.link)
                Text("\(coordinator.backlinks.count)")
            }
            .foregroundStyle(.appText)
        }
    }
    
    private func editButton(coordinator: PageDetailCoordinator) -> some View {
        Button(action: {
            HapticFeedback.shared.trigger(.selection)
            if coordinator.isEditing {
                Task { await store.updatePage(coordinator.page, forceDeepScan: false) }
            }
            coordinator.isEditing.toggle()
        }) {
            Image(systemName: coordinator.isEditing ? DesignTokens.Icons.check : DesignTokens.Icons.squareAndPencil)
                .foregroundStyle(coordinator.isEditing ? Color.theme.green : .appText)
        }
    }
    
    private func aiMenuButton(coordinator: PageDetailCoordinator) -> some View {
        PageDetailAIMenuButton(
            isDisabled: coordinator.isEditing,
            onGenerateSummary: { coordinator.generateSummary() },
            onExtractActions: { coordinator.extractActions() },
            onMindmap: { coordinator.performSynthesis(type: .mindmap) },
            onQuiz: { coordinator.performSynthesis(type: .quiz) },
            onSlides: { coordinator.performSynthesis(type: .slides) },
            onReport: { coordinator.performSynthesis(type: .report) },
            onInfographic: { coordinator.performSynthesis(type: .infographic) },
            onShowSnapshotHistory: { coordinator.showSnapshotHistory = true },
            onExpandContent: { coordinator.expandContent() },
            onFindRelatedLinks: { coordinator.findRelatedLinks() }
        )
    }
    
    private var welcomeAhaPromptCard: some View {
        VStack(alignment: .leading, spacing: DesignTokens.Spacing.medium) {
            HStack(spacing: DesignTokens.Spacing.small) {
                Image(systemName: DesignTokens.Icons.sparkles)
                    .font(.title2)
                    .foregroundStyle(LinearGradient(
                        colors: [.appAccent, Color.theme.orange],
                        startPoint: .topLeading,
                        endPoint: .bottomTrailing
                    ))
                
                Text(L10n.Common.Demo.Welcome.cardTitle)
                    .font(.headline)
                    .fontWeight(.bold)
                    .foregroundStyle(.appText)
            }
            
            Text(L10n.Common.Demo.Welcome.cardDesc)
                .font(.subheadline)
                .foregroundStyle(.appSecondary)
                .fixedSize(horizontal: false, vertical: true)
            
            Button(action: {
                HapticFeedback.shared.trigger(.selection)
                router.pendingInitialChatPrompt = L10n.Common.Demo.Welcome.prompt
                router.navigateToTool(.chat)
            }) {
                HStack(spacing: DesignTokens.Spacing.small) {
                    Text("\(L10n.Common.Demo.Welcome.cardRecommend)\"\(L10n.Common.Demo.Welcome.prompt)\"")
                        .font(.subheadline)
                        .fontWeight(.semibold)
                        .lineLimit(1)
                    
                    Image(systemName: DesignTokens.Icons.arrowRight)
                        .font(.caption)
                        .fontWeight(.bold)
                }
                .accentCapsuleStyle(
                    horizontalPadding: DesignTokens.Spacing.medium,
                    verticalPadding: DesignTokens.Spacing.small,
                    gradientEndOpacity: DesignTokens.Opacity.prominent
                )
                .shadow(color: .appAccent.opacity(DesignTokens.Opacity.shadow), radius: 5, x: 0, y: 3)
            }
            .buttonStyle(ScaleButtonStyle())
        }
        .padding(DesignTokens.Spacing.standardPadding)
        .background(
            RoundedRectangle(cornerRadius: DesignTokens.Radius.card)
                .fill(Color.appCard.opacity(DesignTokens.Opacity.dim))
        )
        .overlay(
            RoundedRectangle(cornerRadius: DesignTokens.Radius.card)
                .stroke(
                    LinearGradient(
                        colors: [.appAccent.opacity(DesignTokens.Opacity.disabled), .orange.opacity(DesignTokens.Opacity.medium)],
                        startPoint: .topLeading,
                        endPoint: .bottomTrailing
                    ),
                    lineWidth: DesignTokens.SystemStroke.divider
                )
        )
        .shadow(color: .primary.opacity(DesignTokens.Opacity.ghost), radius: 10, x: 0, y: 5)
        .padding(.vertical, DesignTokens.Spacing.medium)
    }
    
    var body: some View {
        Group {
            if let coordinator = coordinator {
                mainDetailView(coordinator: coordinator)
            } else {
                Color.clear
                    .onAppear {
                        self.coordinator = PageDetailCoordinator(page: page)
                    }
            }
        }
        .onChange(of: page.id) { _, _ in
            // 兜底防复用：当父容器未附加 .id(page.id) 而直接替换 page 时，确保重建详情协调器
            self.recommendations = []
            self.coordinator = PageDetailCoordinator(page: page)
        }
    }
    
    @ViewBuilder
    private func mainDetailView(coordinator: PageDetailCoordinator) -> some View {
        let baseContent = ScrollViewReader { _ in
            detailScrollView(coordinator: coordinator)
        }
        .frame(maxWidth: idiom == .mac ? .infinity : DesignSystem.Layout.maxReadWidth, alignment: .leading)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(PageBackgroundView(accentColor: Color.fromModelColorName(coordinator.page.pageType.colorName)))
        .safeAreaInset(edge: .top) {
            VStack(spacing: .zero) {
                if isEmbeddedInSplitPane {
                    embeddedActionBar(coordinator: coordinator)
                    Divider()
                }
                safeAreaHeader(coordinator: coordinator)
            }
        }

        let content: AnyView = if isEmbeddedInSplitPane {
            AnyView(baseContent)
        } else {
            AnyView(
                baseContent.appSubPageToolbar(title: coordinator.page.title) {
                    HStack(spacing: DesignTokens.Spacing.small) {
                        pinButton(coordinator: coordinator)
                        backlinksButton(coordinator: coordinator)
                        editButton(coordinator: coordinator)
                        aiMenuButton(coordinator: coordinator)
                    }
                }
            )
        }

        applyLifecycle(
            applySheetsAndModifiers(content, coordinator: coordinator),
            coordinator: coordinator
        )
        .inspector(isPresented: Binding(
            get: { idiom == .mac && showMacInspector },
            set: { showMacInspector = $0 }
        )) {
            ScrollView {
                PageDetailMetadataSection(
                    page: coordinator.page,
                    backlinks: coordinator.backlinks,
                    recommendations: recommendations
                )
                .padding(DesignTokens.Spacing.standardPadding)
            }
            .inspectorColumnWidth(
                min: DesignTokens.Metrics.macSidebarWidth,
                ideal: DesignTokens.Metrics.snapshotSidebarWidth,
                max: DesignTokens.Spacing.Sidebar.popoverDefaultWidth
            )
        }
        .onReceive(NotificationCenter.default.publisher(for: .toggleInspector)) { _ in
            if idiom == .mac {
                withAnimation(.appStandard) { showMacInspector.toggle() }
            }
        }
    }

    private func embeddedActionBar(coordinator: PageDetailCoordinator) -> some View {
        HStack(spacing: DesignTokens.Spacing.medium) {
            Text(coordinator.page.title)
                .font(.headline)
                .foregroundStyle(.appText)
                .lineLimit(1)
            Spacer()
            pinButton(coordinator: coordinator)
            backlinksButton(coordinator: coordinator)
            editButton(coordinator: coordinator)
            aiMenuButton(coordinator: coordinator)
        }
        .padding(.horizontal, DesignTokens.Spacing.standardPadding)
        .padding(.vertical, DesignTokens.Spacing.small)
        .background(Color.appBackground.opacity(DesignTokens.Opacity.prominent))
    }

    private func detailScrollView(coordinator: PageDetailCoordinator) -> some View {
        ScrollView {
            VStack(spacing: 0) {
                Color.clear.frame(height: DesignTokens.Spacing.mediumRadius)
                
                VStack(alignment: .leading, spacing: 0) {
                    PageDetailAISection(page: coordinator.page, onLinkTap: navigateToPage, onMerge: coordinator.mergeAIResult)
                        .id("aiResultSection")
                        .padding(.bottom, DesignTokens.Spacing.standardPadding)
                    
                    Group {
                        PageDetailContentSection(
                            page: Binding(get: { coordinator.page }, set: { coordinator.page = $0 }),
                            isEditing: Binding(get: { coordinator.isEditing }, set: { coordinator.isEditing = $0 }),
                            onLinkTap: navigateToPage
                        )
                        
                        if coordinator.page.sourceURL != nil || coordinator.page.sourceType != nil {
                            sourceCitationBar(coordinator: coordinator)
                        }

                        if coordinator.page.title == L10n.Common.Demo.Welcome.title {
                            welcomeAhaPromptCard
                        }

                        potentialLinksSection(coordinator: coordinator)

                        if idiom != .mac {
                            Divider().background(Color.appBorder)
                            PageDetailMetadataSection(page: coordinator.page, backlinks: coordinator.backlinks, recommendations: recommendations)
                        }
                    }
                    .padding(.horizontal)
                }
            }
        }
        .scrollIndicators(.hidden)
    }

    private func safeAreaHeader(coordinator: PageDetailCoordinator) -> some View {
        VStack(spacing: 0) {
            if router.navigationHistory.count > 1 {
                BreadcrumbView(
                    history: Array(router.navigationHistory.dropLast()),
                    onNavigate: { id in
                        let targetPage = store.pages.first { $0.id == id }
                        if let target = targetPage {
                            navigateToPage(target.title)
                        }
                    },
                    onGoHome: {
                        router.popToRoot()
                        router.clearHistory()
                    }
                )
                .transition(.move(edge: .top).combined(with: .opacity))
            }

            PageDetailHeader(page: coordinator.page, heroNamespace: heroNamespace)
                .padding(.top, router.navigationHistory.isEmpty ? DesignSystem.Layout.tightPadding : 0)
                .background(.ultraThinMaterial)
        }
        // 36pt 是 iPad 悬浮 TabBar 的避让量；macOS 原生工具栏下会增加无谓留白。
        .padding(.top, idiom != .mac && appEnv.screenClass != .compact ? FeatureConstants.TaskCenterLayout.iPadDetailTopOffset : 0)
        .frame(maxWidth: idiom == .mac ? .infinity : DesignSystem.Layout.maxReadWidth, alignment: .leading)
        .overlay(
            Divider().background(Color.appBorder),
            alignment: .bottom
        )
    }

    private func applySheetsAndModifiers<V: View>(_ view: V, coordinator: PageDetailCoordinator) -> some View {
        view
            .confirmationDialog(L10n.Knowledge.Page.confirmDelete, isPresented: Binding(get: { coordinator.showDeleteConfirmation }, set: { coordinator.showDeleteConfirmation = $0 })) {
                let deleteTitle = L10n.Vault.Page.deletePageTitle(coordinator.page.title)
                Button(deleteTitle, role: .destructive) {
                    Task { await coordinator.deletePage() }
                }
                Button(L10n.Common.cancel, role: .cancel) {}
            } message: {
                Text(L10n.Knowledge.Page.deleteMessage)
            }
            .appAdaptiveSheet(isPresented: Binding(get: { coordinator.showBacklinks }, set: { coordinator.showBacklinks = $0 }), preset: .standard) {
                BacklinksView(page: coordinator.page)
            }
            .appAdaptiveSheet(isPresented: Binding(get: { coordinator.showIconPicker }, set: { coordinator.showIconPicker = $0 }), preset: .standard) {
                IconPickerView(
                    selectedIcon: Binding(
                        get: { coordinator.page.customIcon },
                        set: { newIcon in
                            var updated = coordinator.page
                            updated.customIcon = newIcon
                            Task { await store.updatePage(updated, forceDeepScan: false) }
                            coordinator.page = updated
                        }
                    ),
                    isPresentedAsSheet: true
                )
            }
            .appAdaptiveSheet(isPresented: Binding(get: { coordinator.showSnapshotHistory }, set: { coordinator.showSnapshotHistory = $0 }), preset: .large) {
                PageHistoryView(page: coordinator.page)
            }
    }

    private func applyLifecycle<V: View>(_ view: V, coordinator: PageDetailCoordinator) -> some View {
        view
            .onChange(of: coordinator.page) { _, newValue in
                if !coordinator.isEditing, store.pages.first(where: { $0.id == newValue.id }) != newValue {
                    Task { await store.updatePage(newValue, forceDeepScan: false) }
                }
            }
            .onAppear {
                router.addToHistory(coordinator.page)
                Task {
                    recommendations = await aiStore.findSimilarPages(for: coordinator.page)
                }
            }
            .onChange(of: coordinator.page) { _, newValue in
                router.addToHistory(newValue)
                Task {
                    recommendations = await aiStore.findSimilarPages(for: newValue)
                }
            }
            .quizPresentation(activeQuiz: Binding(get: { aiStore.activeQuiz }, set: { aiStore.activeQuiz = $0 }))
    }

    private func sourceCitationBar(coordinator: PageDetailCoordinator) -> some View {
        VStack(alignment: .leading, spacing: DesignTokens.Spacing.tightPadding) {
            Label(L10n.Knowledge.Page.sourceCitation, systemImage: DesignTokens.Icons.link)
                .font(.caption.weight(.semibold))
                .foregroundStyle(.appSecondary)
            sourceCitationDetails(coordinator: coordinator)
        }
        .padding(DesignTokens.Spacing.medium)
        .background(Color.appCard.opacity(DesignTokens.Opacity.soft))
        .clipShape(RoundedRectangle(cornerRadius: DesignTokens.Spacing.smallRadius))
        .padding(.vertical, DesignTokens.Spacing.tightPadding)
    }

    private func sourceCitationDetails(coordinator: PageDetailCoordinator) -> some View {
        HStack(spacing: DesignTokens.Spacing.medium) {
            if let url = coordinator.page.sourceURL {
                sourceCitationLinkButton(url: url, coordinator: coordinator)
            }
            if let st = coordinator.page.sourceType {
                Label("\(L10n.Knowledge.Page.sourceTypeFile): \(st)", systemImage: DesignTokens.Icons.doc)
                    .font(.caption2)
                    .foregroundStyle(.appSecondary)
            }
            if let fs = coordinator.page.fileSize {
                Text(ByteCountFormatter.string(fromByteCount: fs, countStyle: .file))
                    .font(.caption2)
                    .foregroundStyle(.appSecondary)
            }
        }
    }

    private func sourceCitationLinkButton(url: String, coordinator: PageDetailCoordinator) -> some View {
        InsightSourceButton(
            sourceURL: url,
            displaySourceIcon: coordinator.page.displaySourceIcon,
            displaySourceName: coordinator.page.displaySourceName,
            isLocalFile: coordinator.page.isLocalFileSource,
            copiedURL: copiedUrl,
            onCopy: { _ in
                pasteboard.string = url
                withAnimation(.spring()) {
                    self.copiedUrl = url
                }
                Task {
                    let copyFeedbackDurationNs: UInt64 = 2_000_000_000
                    try? await Task.sleep(nanoseconds: copyFeedbackDurationNs)
                    withAnimation(.spring()) {
                        if self.copiedUrl == url {
                            self.copiedUrl = nil
                        }
                    }
                }
            },
            onOpen: { urlObject in
                Task { await urlOpener.open(urlObject) }
            }
        )
    }

    private func navigateToPage(_ title: String) {
        if let target = store.pages.first(where: { $0.title == title }) {
            router.navigate(to: .pageDetail(id: target.id))
        }
    }

    @ViewBuilder
    private func potentialLinksSection(coordinator: PageDetailCoordinator) -> some View {
        let relevantLinks = aiStore.potentialLinks.filter { $0.sourcePageID == coordinator.page.id }
        
        Group {
            if aiStore.isScanningAI {
                VStack(alignment: .leading, spacing: DesignTokens.Spacing.medium) {
                    HStack(spacing: DesignTokens.Spacing.small) {
                        ProgressView()
                            .controlSize(.small)
                        Text(L10n.Knowledge.Page.AI.potentialLinksScanning)
                            .font(.subheadline)
                            .foregroundStyle(.appSecondary)
                    }
                    .scanStatusBackground(backgroundOpacity: DesignTokens.Opacity.atomic, useAccent: true)
                    .padding(.vertical, DesignTokens.Spacing.small)
                }
            } else if !relevantLinks.isEmpty {
                VStack(alignment: .leading, spacing: DesignTokens.Spacing.medium) {
                    HStack(spacing: DesignTokens.Spacing.small) {
                        Image(systemName: DesignTokens.Icons.linkBadgePlus)
                            .foregroundStyle(.appAccent)
                        Text(L10n.Knowledge.Page.AI.potentialLinksTitle)
                            .font(.headline)
                            .foregroundStyle(.appText)
                    }
                    .padding(.bottom, DesignTokens.Spacing.tiny)
                    
                    VStack(spacing: DesignTokens.Spacing.tightPadding) {
                        ForEach(relevantLinks) { link in
                            potentialLinkRow(link: link, store: store, aiStore: aiStore)
                        }
                    }
                }
                .aiRecommendationCardStyle()
            } else if coordinator.hasScannedForLinks {
                VStack(alignment: .leading, spacing: DesignTokens.Spacing.medium) {
                    HStack(spacing: DesignTokens.Spacing.small) {
                        Image(systemName: DesignTokens.Icons.settingsAbout)
                            .foregroundStyle(.appSecondary)
                        Text(L10n.Knowledge.Page.AI.potentialLinksEmpty)
                            .font(.subheadline)
                            .foregroundStyle(.appSecondary)
                    }
                    .scanStatusBackground(backgroundOpacity: DesignTokens.Opacity.dim, useAccent: false)
                    .padding(.vertical, DesignTokens.Spacing.small)
                }
            }
        }
    }

    @ViewBuilder
    private func potentialLinkRow(link: PotentialLinkSuggestion, store: AppStore, aiStore: AIWorkflowStore) -> some View {
        HStack {
            VStack(alignment: .leading, spacing: DesignTokens.Spacing.atomic) {
                HStack(spacing: DesignTokens.Spacing.tiny) {
                    Text(link.sourceTitle)
                        .font(.subheadline.bold())
                        .foregroundStyle(.appText)
                    Image(systemName: DesignTokens.Icons.forward)
                        .font(.caption2)
                        .foregroundStyle(.appSecondary)
                    Text("[[\(link.targetTitle)]]")
                        .font(.subheadline.bold())
                        .foregroundStyle(.appAccent)
                }
            }
            
            Spacer()
            
            Button(action: {
                Task {
                    await store.applyPotentialLink(link)
                    aiStore.removePotentialLink(id: link.id)
                    toastManager.show(type: .success, message: L10n.Lint.apply)
                }
            }) {
                Text(L10n.Lint.apply)
                    .font(.caption.bold())
                    .foregroundStyle(.white)
                    .padding(.horizontal, DesignTokens.Spacing.medium)
                    .padding(.vertical, DesignTokens.Spacing.tiny)
                    .background(Color.appAccent)
                    .clipShape(Capsule())
            }
            .buttonStyle(ScaleButtonStyle())
        }
        .borderedCardStyle(
            horizontalPadding: DesignTokens.Spacing.medium,
            verticalPadding: DesignTokens.Spacing.medium,
            backgroundOpacity: DesignTokens.Opacity.solid,
            cornerRadius: DesignTokens.Spacing.tightPadding,
            borderWidth: DesignTokens.SystemStroke.divider,
            borderColor: .appBorder,
            borderOpacity: DesignTokens.Colors.Opacity.glassOpacity
        )
    }
}

// MARK: - 扫描状态背景修饰符
private extension View {
    /// 扫描状态卡片背景：padding + frame(maxWidth) + background(RoundedRectangle.fill)
    func scanStatusBackground(backgroundOpacity: Double, useAccent: Bool) -> some View {
        self
            .padding()
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(
                RoundedRectangle(cornerRadius: DesignTokens.Spacing.largeRadius)
                    .fill(useAccent ? Color.appAccent.opacity(backgroundOpacity) : Color.appCard.opacity(backgroundOpacity))
            )
    }
}
