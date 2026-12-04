//
//  KnowledgePageListView.swift
//  ZhiYu
//
//  Created by Antigravity on 2026/05/23.
//  Copyright © 2026 WangChong. All rights reserved.
//
//  系统层级：[L3] 表现层
//  核心职责：构建 KnowledgePageList 界面的 UI 视图层组件。
//
import SwiftUI
import UFPCore
import Dependencies
import UFPDesignSystem

// MARK: - Index View (entry point with NavigationStack)
@MainActor
struct KnowledgePageListView: View {
    var filterType: PageType?
    var body: some View {
        KnowledgePageListContent(filterType: filterType)
    }
}

// MARK: - 宽画布三栏选中状态辅助器（纯函数，支持单元测试）
enum KnowledgeWorkspaceSelection {
    static func resolveSelection(currentID: UUID?, in pages: [KnowledgePage]) -> UUID? {
        if let currentID, pages.contains(where: { $0.id == currentID }) {
            return currentID
        }
        return pages.first?.id
    }

    static func moveSelection(currentID: UUID?, in pages: [KnowledgePage], delta: Int) -> UUID? {
        guard !pages.isEmpty else { return nil }
        guard let currentID, let idx = pages.firstIndex(where: { $0.id == currentID }) else {
            return pages.first?.id
        }
        let nextIndex = min(max(idx + delta, 0), pages.count - 1)
        return pages[nextIndex].id
    }
}

// MARK: - Knowledge Page List Content (for use inside parent NavigationStack)
@MainActor
struct KnowledgePageListContent: View {
    @Environment(AppStore.self) var store
    @Environment(Router.self) var router
    @Environment(ThemeManager.self) var themeManager
    @Environment(\.interfaceIdiom) private var idiom
    @Environment(\.isWideCanvas) private var isWideCanvas
    var filterType: PageType?
    
    /// 全局注入的平台设备环境
    @Dependency(\.appEnvironment) private var appEnv: any AppEnvironmentProtocol
    
    @State private var showDeleteConfirmation = false
    @State private var pageToDelete: KnowledgePage?
    @State private var showInsights = false
    @State private var searchText = ""
    @State private var selectedPageID: UUID?
    @State private var isFocusMode = false
    @State private var selectedInlineFilter: PageType?
    
    // 全局混合搜索与语义检索核心状态
    @State private var searchResults: [KnowledgePage] = []
    @State private var isSearchingAdvanced = false
    @State private var searchTask: Task<Void, Never>?
    
    private var totalLinks: Int {
        store.pages.reduce(0) { $0 + $1.outgoingLinks.count }
    }
    
    private func filteredPages(for type: PageType) -> [KnowledgePage] {
        if isSearchingAdvanced {
            // 如果处于高级全文搜索模式下，直接按 SearchStore 算出的 RRF 混合排名的权重顺序输出过滤列表，不进行强制字典序重排
            return searchResults.filter { $0.pageType == type }
        }
        
        // 否则回退为原本的笔记本页面全量字典序排序
        return store.pages.filter { $0.pageType == type }.sorted { $0.title < $1.title }
    }
    
    private var hasSearchResults: Bool {
        if let filterType {
            return !filteredPages(for: filterType).isEmpty
        }
        // 空搜索与有搜索均检查所有类型是否有页面
        return PageType.allCases.contains { type in
            !filteredPages(for: type).isEmpty
        }
    }

    private func triggerSearch(query: String) {
        searchTask?.cancel()
        
        let cleanedQuery = query.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !cleanedQuery.isEmpty else {
            withAnimation(.easeInOut) {
                searchResults = []
                isSearchingAdvanced = false
            }
            return
        }
        
        searchTask = Task {
            // 防抖 150ms 确连贯输入体验与节省 SQLite 核心物理 FTS5 开销
            let searchDebounceMs = 150
            try? await Task.sleep(for: .milliseconds(searchDebounceMs))
            if Task.isCancelled { return }
            
            let results = await store.searchStore.performAdvancedSearch(query: cleanedQuery)
            if Task.isCancelled { return }
            
            await MainActor.run {
                withAnimation(.easeInOut) {
                    self.searchResults = results
                    self.isSearchingAdvanced = true
                }
            }
        }
    }

    var body: some View {
        // swiftlint:disable:next redundant_discardable_let
        let _ = (showDeleteConfirmation, showInsights)
        ZStack(alignment: .top) {
            // 1. 方案 D 沉浸式高级背景 (同步 Hub 设计语言)
            ZStack {
                // 1. 底层：通透感深色背景
                themeManager.pageBackground().opacity(DesignTokens.Colors.Opacity.translucentOpacity)
                
                MeshGradientView()
                    .blur(radius: DesignSystem.Gallery.blurRadius)
            }
            .ignoresSafeArea()
            
            if isWideCanvas {
                wideWorkspaceBody
            } else {
                ZStack(alignment: .bottomTrailing) {
                    ScrollView {
                        VStack(spacing: DesignTokens.Spacing.loosePadding) {
                            listView
                        }
                        // 仅 iPad 悬浮 TabBar 需要 48pt 避让；macOS 已使用原生工具栏，偏移会造成顶部大片空白。
                        .padding(.top, idiom != .mac && appEnv.screenClass != .compact ? FeatureConstants.TaskCenterLayout.iPadTabBarTopOffset : 0)
                    }
                    .scrollIndicators(.hidden)

                    if idiom == .iPhone {
                        Button {
                            HapticFeedback.shared.trigger(.selection)
                            NotificationCenter.default.post(name: .createNewPage, object: nil)
                        } label: {
                            Image(systemName: DesignTokens.Icons.plus)
                                .font(.title3.weight(.bold))
                                .foregroundStyle(.white)
                                .frame(width: DesignTokens.Metrics.largeIconBoxSize, height: DesignTokens.Metrics.largeIconBoxSize)
                                .background(Color.appAccent)
                                .clipShape(Circle())
                                .shadow(color: Color.appAccent.opacity(DesignTokens.Opacity.shadow), radius: DesignTokens.Spacing.shadowRadius, y: DesignTokens.Spacing.shadowY)
                        }
                        .buttonStyle(.plain)
                        .padding(.trailing, DesignTokens.Spacing.standardPadding)
                        .padding(.bottom, DesignTokens.Spacing.loosePadding)
                        .accessibilityLabel(L10n.Creation.newPage)
                    }
                }
            }
            
        }
        .appSubPageToolbar(title: filterType?.displayName ?? L10n.Common.Sidebar.pageList)
        .navigationBarBackButtonHidden(false)
        .onAppear { syncWideCanvasSelection() }
        .onChange(of: store.pages.map(\.id)) { _, _ in syncWideCanvasSelection() }
        .onChange(of: searchResults.map(\.id)) { _, _ in syncWideCanvasSelection() }
        .onChange(of: selectedInlineFilter) { _, _ in syncWideCanvasSelection() }
        .onChange(of: searchText) { _, newValue in
            triggerSearch(query: newValue)
        }
        .onReceive(NotificationCenter.default.publisher(for: NSNotification.Name("toggleDisplayMode"))) { _ in
            // 响应全局模式切换（如果需要）
            HapticFeedback.shared.trigger(.selection)
        }
        .appAdaptiveSheet(isPresented: $showInsights, preset: .large) {
            VaultInsightsPanel()
        }
        .confirmationDialog(
            pageToDelete.map { L10n.Vault.Page.deletePageTitle( $0.title) } ?? L10n.Knowledge.Page.deletePage,
            isPresented: $showDeleteConfirmation,
            titleVisibility: .visible
        ) {
            Button(L10n.Knowledge.Page.deletePage, role: .destructive) {
                if let page = pageToDelete {
                    Task { await store.deletePage(page) }
                    HapticFeedback.shared.trigger(.success)
                }
            }
            Button(L10n.Common.cancel, role: .cancel) {
                pageToDelete = nil
            }
        } message: {
            Text(L10n.Settings.clearAll.message)
        }
    }
    
    @ViewBuilder
    private var listView: some View {
        LazyVStack(spacing: DesignTokens.Spacing.standardPadding, pinnedViews: [.sectionHeaders]) {
            // 全局统一的高级毛玻璃搜索输入卡片，完美融合于顶端！
            searchBarSection

            if idiom == .iPhone && filterType == nil && searchText.isEmpty {
                mobileQuickCapabilitiesStrip
            }

            if filterType == nil && searchText.isEmpty {
                summarySection
            }

            if store.searchStore.isSearching {
                // 如果正在执行混合检索，展示高精度骨架屏呼吸卡片
                VStack(spacing: DesignTokens.Spacing.standardPadding) {
                    ForEach(0..<FeatureConstants.KnowledgePageList.skeletonRowCount, id: \.self) { _ in
                        SkeletonListRow()
                    }
                    .padding(.top, DesignTokens.Spacing.wide)
                }
            } else if hasSearchResults {
                if filterType == nil || filterType == .entity {
                    entitySection
                }

                if filterType == nil || filterType == .concept {
                    conceptSection
                }

                if filterType == nil || filterType == .source {
                    sourceSection
                }

                if filterType == nil || filterType == .comparison {
                    comparisonSection
                }

                if filterType == nil || filterType == .raw {
                    rawSection
                }
            } else {
                AppEmptyState.simple(
                    icon: DesignTokens.Icons.weeklyInsight,
                    title: L10n.Search.noResults,
                    description: L10n.Search.noResultsHint
                )
                .padding(.top, DesignTokens.Spacing.Sidebar.backButtonWidth)
            }
        }
        .padding(.horizontal, DesignTokens.Spacing.standardPadding)
        .padding(.vertical, DesignTokens.Spacing.loosePadding)
        .padding(.bottom, DesignTokens.Spacing.huge)
    }
    
    @ViewBuilder
    private var summarySection: some View {
        Section {
            HStack(spacing: DesignTokens.Spacing.standardPadding) {
                KnowledgeStatItem(label: L10n.Dashboard.totalPages, value: "\(store.pages.count)", color: .appAccent)
                KnowledgeStatItem(label: L10n.Dashboard.totalLinks, value: "\(totalLinks)", color: .appSource)
                KnowledgeStatItem(label: L10n.Dashboard.pageList.tags, value: "\(store.tags.count)", color: .appConcept)
                KnowledgeStatItem(label: L10n.Dashboard.pageList.sources, value: "\(store.sourceCount)", color: .appSource)
            }
            .padding(.horizontal, DesignTokens.Spacing.tiny)
            .padding(.vertical, DesignTokens.Spacing.tiny)
        } header: {
            HStack {
                Text(L10n.Dashboard.pageList.overview)
                    .font(.subheadline.bold())
                    .foregroundStyle(.appSecondary)
                Spacer()
            }
            .padding(.vertical, DesignTokens.Spacing.tiny)
        }
    }
    
    @ViewBuilder
    private func selectablePageRow(_ page: KnowledgePage) -> some View {
        NavigationLink(value: AppRoute.pageDetail(id: page.id)) {
            PageRowView(page: page)
        }
        .accessibilityIdentifier("PageRow_Item")
        .buttonStyle(AppPressButtonStyle())
        .contextMenu {
            pageRowContextMenu(for: page)
        }
    }

    @ViewBuilder
    private func pageRowContextMenu(for page: KnowledgePage) -> some View {
        Button {
            Task {
                var updated = page
                updated.isPinned.toggle()
                await store.updatePage(updated, forceDeepScan: false)
            }
        } label: {
            Label(L10n.Common.pinned, systemImage: page.isPinned ? DesignTokens.Icons.pinFill : DesignTokens.Icons.pin)
        }

        Button {
            AppPasteboard.string = "[[\(page.title)]]"
            HapticFeedback.shared.trigger(.selection)
        } label: {
            Label(L10n.Common.copyPageLink, systemImage: DesignTokens.Icons.link)
        }

        Button(role: .destructive) {
            pageToDelete = page
            showDeleteConfirmation = true
        } label: {
            Label(L10n.Common.delete, systemImage: DesignTokens.Icons.delete)
        }
    }

    @ViewBuilder
    private var entitySection: some View {
        pageTypeSection(for: .entity, label: L10n.Dashboard.pageList.entityCount(filteredPages(for: .entity).count), icon: DesignTokens.Icons.entity, color: .appEntity)
    }

    @ViewBuilder
    private var conceptSection: some View {
        pageTypeSection(for: .concept, label: L10n.Dashboard.pageList.conceptCount(filteredPages(for: .concept).count), icon: DesignTokens.Icons.concept, color: .appConcept)
    }

    @ViewBuilder
    private var sourceSection: some View {
        pageTypeSection(for: .source, label: L10n.Dashboard.pageList.sourceCount(filteredPages(for: .source).count), icon: DesignTokens.Icons.source, color: .appSource)
    }

    @ViewBuilder
    private var comparisonSection: some View {
        pageTypeSection(for: .comparison, label: L10n.Dashboard.pageList.comparisonCount(filteredPages(for: .comparison).count), icon: DesignTokens.Icons.comparison, color: .appComparison)
    }

    @ViewBuilder
    private var rawSection: some View {
        pageTypeSection(for: .raw, label: L10n.Dashboard.pageList.rawCount(filteredPages(for: .raw).count), icon: DesignTokens.Icons.raw, color: Color.theme.gray)
    }

    /// 通用页面类型分区：macOS 自适应多列网格，移动端单列堆栈
    @ViewBuilder
    private func pageTypeSection(for type: PageType, label: String, icon: String, color: Color) -> some View {
        let pages = filteredPages(for: type)
        if !pages.isEmpty {
            Section {
                if idiom == .mac {
                    LazyVGrid(
                        columns: [GridItem(.adaptive(minimum: DesignTokens.Spacing.Sidebar.popoverDefaultWidth), spacing: DesignTokens.Spacing.medium)],
                        spacing: DesignTokens.Spacing.medium
                    ) {
                        ForEach(pages) { page in
                            selectablePageRow(page)
                        }
                    }
                } else {
                    VStack(spacing: DesignTokens.Spacing.medium) {
                        ForEach(pages) { page in
                            selectablePageRow(page)
                        }
                    }
                }
            } header: {
                HStack {
                    Label(label, systemImage: icon)
                        .font(.subheadline.bold())
                        .foregroundStyle(color)
                    Spacer()
                }
                .padding(.vertical, DesignTokens.Spacing.tiny)
            }
        }
    }
    
    @ViewBuilder
    private var searchBarSection: some View {
        InsightSearchBar(
            placeholder: L10n.SearchPlaceholder,
            text: $searchText,
            onSubmit: { triggerSearch(query: searchText) },
            accessibilityIdentifier: FeatureConstants.AccessibilityID.searchPlaceholder,
            horizontalPadding: DesignTokens.Spacing.tiny,
            bottomPadding: DesignTokens.Spacing.tiny
        )
    }

    /// iPhone 紧凑横向能力直达条（仪表 / 周报 / 标签 / 健康检查）
    private var mobileQuickCapabilitiesStrip: some View {
        ScrollView(.horizontal, showsIndicators: false) {
            HStack(spacing: DesignTokens.Spacing.small) {
                mobileCapabilityChip(title: L10n.Common.Sidebar.dashboard, icon: DesignTokens.Icons.dashboard, color: Color.theme.blue) {
                    router.navigate(to: .dashboard)
                }
                mobileCapabilityChip(title: L10n.Common.Sidebar.weeklyInsight, icon: DesignTokens.Icons.weeklyInsight, color: Color.theme.purple) {
                    router.navigate(to: .weeklyReport)
                }
                mobileCapabilityChip(title: L10n.Common.Sidebar.tagManager, icon: DesignTokens.Icons.tagFill, color: Color.theme.orange) {
                    router.navigate(to: .tagCloud)
                }
                mobileCapabilityChip(title: L10n.Common.Sidebar.healthCheck, icon: DesignTokens.Icons.healthCheck, color: Color.theme.green) {
                    router.navigate(to: .lint)
                }
            }
            .padding(.horizontal, DesignTokens.Spacing.tiny)
        }
    }

    private func mobileCapabilityChip(title: String, icon: String, color: Color, action: @escaping () -> Void) -> some View {
        Button {
            HapticFeedback.shared.trigger(.selection)
            action()
        } label: {
            Label(title, systemImage: icon)
                .font(.caption.weight(.semibold))
                .foregroundStyle(color)
                .padding(.horizontal, DesignTokens.Spacing.medium)
                .padding(.vertical, DesignTokens.Spacing.small)
                .background(color.opacity(DesignTokens.Opacity.subtle))
                .clipShape(Capsule())
        }
        .buttonStyle(.plain)
    }

    // MARK: - 宽画布三栏 Master-Detail 工作台（macOS / iPadOS 横屏）

    private var wideCanvasPages: [KnowledgePage] {
        let base = isSearchingAdvanced ? searchResults : store.pages.sorted { $0.updatedAt > $1.updatedAt }
        let activeType = filterType ?? selectedInlineFilter
        guard let activeType else { return base }
        return base.filter { $0.pageType == activeType }
    }

    private var activeSelectedPage: KnowledgePage? {
        guard let selectedPageID else { return wideCanvasPages.first }
        return wideCanvasPages.first(where: { $0.id == selectedPageID }) ?? wideCanvasPages.first
    }

    private func syncWideCanvasSelection() {
        guard isWideCanvas else { return }
        selectedPageID = KnowledgeWorkspaceSelection.resolveSelection(
            currentID: selectedPageID,
            in: wideCanvasPages
        )
    }

    @ViewBuilder
    private var wideWorkspaceBody: some View {
        if isFocusMode {
            wideDetailCanvas
        } else {
            AdaptiveSplitPane(
                persistenceKey: FeatureConstants.WorkspaceV2.SplitPersistenceKey.knowledge,
                minLeadingWidth: FeatureConstants.WorkspaceV2.knowledgeListMinWidth,
                defaultLeadingWidth: FeatureConstants.WorkspaceV2.knowledgeListDefaultWidth,
                maxLeadingWidth: FeatureConstants.WorkspaceV2.knowledgeListMaxWidth
            ) {
                wideListColumn
            } trailing: {
                wideDetailCanvas
            }
        }
    }

    private var wideListColumn: some View {
        VStack(spacing: DesignTokens.Spacing.small) {
            searchBarSection
                .padding(.horizontal, DesignTokens.Spacing.medium)
                .padding(.top, DesignTokens.Spacing.medium)

            if filterType == nil {
                ScrollView(.horizontal, showsIndicators: false) {
                    PageTypeFilterPills(filterType: $selectedInlineFilter)
                }
                .padding(.horizontal, DesignTokens.Spacing.medium)
            }

            if store.searchStore.isSearching {
                VStack(spacing: DesignTokens.Spacing.medium) {
                    ForEach(0..<FeatureConstants.KnowledgePageList.skeletonRowCount, id: \.self) { _ in
                        SkeletonListRow()
                    }
                }
                .padding(DesignTokens.Spacing.medium)
                Spacer()
            } else if wideCanvasPages.isEmpty {
                AppEmptyState.simple(
                    icon: DesignTokens.Icons.weeklyInsight,
                    title: L10n.Search.noResults,
                    description: L10n.Search.noResultsHint
                )
                .frame(maxWidth: .infinity, maxHeight: .infinity)
            } else {
                ScrollView {
                    LazyVStack(spacing: DesignTokens.Spacing.small) {
                        ForEach(wideCanvasPages) { page in
                            let isSelected = activeSelectedPage?.id == page.id
                            Button {
                                selectedPageID = page.id
                            } label: {
                                PageRowView(page: page)
                                    .overlay(
                                        RoundedRectangle(cornerRadius: DesignTokens.Spacing.cardRadius)
                                            .stroke(
                                                isSelected ? Color.appAccent : Color.clear,
                                                lineWidth: DesignTokens.Spacing.borderWidth
                                            )
                                    )
                            }
                            .buttonStyle(.plain)
                            .accessibilityIdentifier("PageRow_Item")
                            .contextMenu {
                                pageRowContextMenu(for: page)
                            }
                        }
                    }
                    .padding(DesignTokens.Spacing.medium)
                }
            }
        }
        .onKeyPress(.upArrow) {
            selectedPageID = KnowledgeWorkspaceSelection.moveSelection(
                currentID: selectedPageID,
                in: wideCanvasPages,
                delta: -1
            )
            return .handled
        }
        .onKeyPress(.downArrow) {
            selectedPageID = KnowledgeWorkspaceSelection.moveSelection(
                currentID: selectedPageID,
                in: wideCanvasPages,
                delta: 1
            )
            return .handled
        }
    }

    @ViewBuilder
    private var wideDetailCanvas: some View {
        VStack(spacing: .zero) {
            HStack {
                Button {
                    withAnimation(.appStandard) {
                        isFocusMode.toggle()
                    }
                } label: {
                    Label(
                        isFocusMode ? L10n.Common.Workspace.exitFocusMode : L10n.Common.Workspace.focusMode,
                        systemImage: isFocusMode ? DesignTokens.Icons.fullscreenExit : DesignTokens.Icons.fullscreenEnter
                    )
                    .font(.caption.weight(.medium))
                }
                .buttonStyle(.bordered)
                Spacer()
            }
            .padding(.horizontal, DesignTokens.Spacing.standardPadding)
            .padding(.vertical, DesignTokens.Spacing.tiny)

            if let page = activeSelectedPage {
                PageDetailView(page: page, isEmbeddedInSplitPane: true)
                    .id(page.id)
            } else {
                AppEmptyState.simple(
                    icon: DesignTokens.Icons.docRichtext,
                    title: L10n.Common.Workspace.selectPageHint,
                    description: L10n.Search.noResultsHint
                )
                .frame(maxWidth: .infinity, maxHeight: .infinity)
            }
        }
    }
}

// MARK: - Knowledge Stat Item
struct KnowledgeStatItem: View {
    let label: String
    let value: String
    let color: Color

    var body: some View {
        VStack(spacing: DesignTokens.Spacing.tiny) {
            Text(label)
                .font(.caption.weight(.bold))
                .foregroundStyle(.appSecondary)
                .textCase(.uppercase)
            
            Text(value)
                .font(.title3.weight(.bold))
                .foregroundStyle(color)
        }
        .frame(maxWidth: .infinity)
        .padding(.vertical, DesignTokens.Spacing.medium)
        .background(Color.appCard.opacity(DesignTokens.Opacity.prominent))
        .overlay(
            RoundedRectangle(cornerRadius: DesignTokens.Spacing.cardRadius)
                .stroke(.white.opacity(DesignTokens.SystemOpacity.disabled), lineWidth: DesignTokens.SystemStroke.hairline)
        )
        .clipShape(RoundedRectangle(cornerRadius: DesignTokens.Spacing.cardRadius))
        .shadow(color: .primary.opacity(DesignTokens.Spacing.shadowOpacity), radius: DesignTokens.Spacing.small, x: 0, y: DesignTokens.Spacing.tiny)
        .overlay(
            RoundedRectangle(cornerRadius: DesignTokens.Spacing.cardRadius)
                .stroke(color.opacity(DesignTokens.Colors.Opacity.dimmedOpacity), lineWidth: DesignTokens.Spacing.borderWidth)
        )
        .shadow(color: .primary.opacity(DesignTokens.SystemOpacity.ghost), radius: DesignTokens.Spacing.medium, x: 0, y: DesignTokens.Spacing.tiny)
    }
}

// MARK: - App Press Button Style
struct AppPressButtonStyle: ButtonStyle {

    /// 创建Body
    /// - Parameter configuration: configuration
    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .scaleEffect(configuration.isPressed ? DesignSystem.Action.pressScale : 1.0)
            .opacity(configuration.isPressed ? DesignTokens.Colors.Opacity.pressedOpacity : 1.0)
            .animation(.spring(response: DesignTokens.Animation.springResponse, dampingFraction: DesignTokens.Animation.springDamping), value: configuration.isPressed)
    }
}
