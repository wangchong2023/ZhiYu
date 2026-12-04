//
//  SearchView.swift
//  ZhiYu
//
//  Created by Antigravity on 2026/05/23.
//  Copyright © 2026 WangChong. All rights reserved.
//
//  系统层级：[L3] 表现层
//  核心职责：构建 Search 界面的 UI 视图层组件。
//
import SwiftUI
import UFPDesignSystem

/// 搜索双栏工作台游标与选中辅助器（纯函数，支持单元测试）
enum SearchWorkbenchCursor {
    static func clampIndex(current: Int, delta: Int, count: Int) -> Int? {
        guard count > 0 else { return nil }
        return min(max(current + delta, 0), count - 1)
    }

    static func resolveSelectedPage(currentID: UUID?, in pages: [KnowledgePage]) -> KnowledgePage? {
        if let currentID, let matched = pages.first(where: { $0.id == currentID }) {
            return matched
        }
        return pages.first
    }
}

struct SearchView: View {
    private enum RightPaneTab: Hashable {
        case preview
        case diagnostics
    }

    @Environment(KnowledgeStore.self) var store
    @Environment(SearchStore.self) var searchStore
    @Environment(Router.self) var router
    // 初始值 (由外部传入)
    let initialQuery: String?
    let initialFilterType: PageType?
    
    @State private var searchText = ""
    @State private var filterType: PageType?
    @State private var filterStatus: PageStatus?
    @State private var sortBy: SortOption = .updated
    @Environment(ThemeManager.self) var themeManager
    @State private var previewPage: KnowledgePage?
    @State private var selectedPreviewPageID: UUID?
    @State private var rightPaneTab: RightPaneTab = .preview
    @State private var advancedResults: [KnowledgePage] = []
    @State private var useAdvancedSearch = false
    @State private var showDiagnostics = false
    @Environment(\.interfaceIdiom) private var idiom
    @Environment(\.isWideCanvas) private var isWideCanvas
    
    init(initialQuery: String? = nil, initialFilterType: PageType? = nil) {
        self.initialQuery = initialQuery
        self.initialFilterType = initialFilterType
        // 注意：SwiftUI @State 在 init 中只能通过 _ 赋值，但通常我们在 onAppear 中应用初始值更稳妥，
        // 或者在此处直接初始化 _searchText。
        self._searchText = State(initialValue: initialQuery ?? "")
        self._filterType = State(initialValue: initialFilterType)
    }
    
    enum SortOption: String, CaseIterable {
        case updated = "search.sort.recentlyUpdated"
        case created = "search.sort.recentlyCreated"
        case title = "search.sort.title"
        case type = "search.sort.type"
    }
    
    var filteredPages: [KnowledgePage] {
        if useAdvancedSearch && !advancedResults.isEmpty {
            return advancedResults
        }
        
        var result = store.pages
        
        // Text search
        if !searchText.isEmpty {
            let query = searchText.lowercased()
            result = result.filter { page in
                page.title.lowercased().contains(query) ||
                page.content.lowercased().contains(query) ||
                page.tags.contains(where: { $0.lowercased().contains(query) }) ||
                page.aliases.contains(where: { $0.lowercased().contains(query) })
            }
        }
        
        // Type filter
        if let type = filterType {
            result = result.filter { $0.pageType == type }
        }
        
        // Status filter
        if let status = filterStatus {
            result = result.filter { $0.status == status }
        }
        
        // Sort
        switch sortBy {
        case .updated:
            result.sort { $0.updatedAt > $1.updatedAt }
        case .created:
            result.sort { $0.createdAt > $1.createdAt }
        case .title:
            result.sort { $0.title < $1.title }
        case .type:
            result.sort { $0.pageType.rawValue < $1.pageType.rawValue }
        }
        
        return result
    }
    
    var body: some View {
        VStack(spacing: 0) {
            // Search Header (Bar + Filters)
            VStack(spacing: DesignTokens.Spacing.medium) {
                // Unified Search Bar
            // 1. 现代风格搜索区域 (对齐图 3)
            HStack {
                Image(systemName: DesignTokens.Icons.search)
                    .font(.callout.weight(.bold))
                    .foregroundStyle(.appAccent)
                
                TextField(L10n.SearchPlaceholder, text: $searchText)
                    .textFieldStyle(.plain)
                    .font(.callout)
                    .accessibilityIdentifier("searchPlaceholder")
                    .submitLabel(.search)
                    .onSubmit {
                        if !searchText.isEmpty {
                            runAdvancedSearch()
                        }
                    }

                if !searchText.isEmpty {
                    Button(action: {
                        searchText = ""
                        useAdvancedSearch = false
                        advancedResults = []
                    }) {
                        ClearSearchButton()
                    }
                }
            }
            .commonContentPadding()
            .borderedCardStyle(
                horizontalPadding: DesignTokens.Spacing.standardPadding,
                verticalPadding: DesignTokens.SystemSpacing.elementLarge,
                backgroundOpacity: DesignTokens.Opacity.dim,
                cornerRadius: DesignTokens.Spacing.mediumRadius
            )
            .overlay(
                RoundedRectangle(cornerRadius: DesignTokens.Spacing.mediumRadius, style: .continuous)
                    .strokeBorder(.appAccent.opacity(DesignTokens.Opacity.medium), lineWidth: 1)
            )
            .padding(.horizontal, DesignTokens.Spacing.standardPadding)
            .padding(.top, DesignTokens.Spacing.small)
            .padding(.bottom, DesignTokens.Spacing.tiny)
                
                // Filters
                ScrollView(.horizontal, showsIndicators: false) {
                    HStack(spacing: DesignTokens.Spacing.small) {
                        PageTypeFilterPills(
                            filterType: $filterType,
                            triggersHaptic: true,
                            includesAccessibilityID: true
                        )

                        filterDivider()

                        // Status Filters
                        if idiom != .watch {
                            Menu {
                                Button(L10n.Common.all) { filterStatus = nil }
                                ForEach(PageStatus.allCases, id: \.self) { status in
                                    Button(status.displayName) { filterStatus = status }
                                }
                            } label: {
                                filterMenuLabel(
                                    icon: DesignTokens.Icons.flag,
                                    title: filterStatus?.displayName ?? L10n.Knowledge.Page.status,
                                    background: filterStatusBackgroundColor,
                                    foreground: filterStatusLabelColor
                                )
                            }
                            .buttonStyle(.plain)
                        }

                        filterDivider()

                        // Sort options
                        if idiom != .watch {
                            Menu {
                                ForEach(SortOption.allCases, id: \.self) { option in
                                    Button(action: { sortBy = option }) {
                                        Label(L10n.Common.tr(option.rawValue), systemImage: sortBy == option ? DesignTokens.Icons.check : "")
                                    }
                                }
                            } label: {
                                filterMenuLabel(
                                    icon: DesignTokens.Icons.sortUpDown,
                                    title: L10n.Common.tr(sortBy.rawValue),
                                    background: Color.appCard.opacity(DesignTokens.SystemOpacity.active),
                                    foreground: .appSecondary
                                )
                            }
                            .buttonStyle(.plain)
                        }
                    }
                    .padding(.horizontal)
                }
            }
            .padding(.top, DesignTokens.Spacing.medium)
            .background(Color.appBackground.opacity(DesignTokens.Opacity.disabled))
            .background(.ultraThinMaterial)
            
            // Main Results Content
            ZStack {
                if searchStore.isSearching {
                    VStack(spacing: DesignTokens.Spacing.standardPadding) {
                        ForEach(0..<FeatureConstants.SearchView.skeletonRowCount, id: \.self) { _ in
                            SkeletonListRow()
                                .padding(.horizontal)
                        }
                        Spacer()
                    }
                    .padding(.top, DesignSystem.Action.iconSize) // 20
                } else if filteredPages.isEmpty {
                    VStack(spacing: DesignTokens.Spacing.standardPadding) {
                        Spacer()
                        Image(systemName: searchText.isEmpty ? DesignTokens.Icons.search : DesignTokens.Icons.weeklyInsight)
                            .font(.system(size: DesignTokens.Metrics.heroValueSize * FeatureConstants.SearchView.emptyIconSizeMultiplier)) // 48
                            .foregroundStyle(.appSecondary.opacity(DesignTokens.SystemOpacity.soft)) // 0.5
                        
                        Text(searchText.isEmpty ? L10n.SearchPlaceholder : L10n.Search.noResults)
                            .font(.headline)
                            .foregroundStyle(.appSecondary)
                        
                        if !searchText.isEmpty {
                            Text(L10n.Search.noResultsHint)
                                .font(.caption)
                                .foregroundStyle(.appSecondary.opacity(DesignTokens.SystemOpacity.textTertiary)) // 0.7
                                .multilineTextAlignment(.center)
                                .padding(.horizontal, DesignTokens.Spacing.huge)
                        }
                        Spacer()
                    }
                } else if isWideCanvas {
                    wideSearchSplitView
                } else {
                    List {
                        ForEach(filteredPages) { page in
                            Button(action: {
                                HapticFeedback.shared.trigger(.selection)
                                router.navigate(to: .pageDetail(id: page.id))
                            }) {
                                PageRowView(page: page)
                            }
                            .buttonStyle(.plain)
                            .listRowBackground(Color.clear)
                            .skipOnWatch { $0.listRowSeparator(.hidden) }
                            .contextMenu {
                                Button {
                                    HapticFeedback.shared.trigger(.selection)
                                    previewPage = page
                                } label: {
                                    Label(L10n.Common.quickPreview, systemImage: DesignTokens.Icons.eye)
                                }
                                
                                Button {
                                    AppPasteboard.string = "[[\(page.title)]]"
                                } label: {
                                    Label(L10n.Common.copyPageLink, systemImage: DesignTokens.Icons.link)
                                }
                            }
                        }
                    }
                    .listStyle(.plain)
                    .scrollContentBackground(.hidden)
                }
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .animation(.default, value: searchStore.isSearching)
            .animation(.default, value: filteredPages.isEmpty)
            
            // Footer
            if !filteredPages.isEmpty {
                Divider().background(Color.appBorder.opacity(DesignTokens.SystemOpacity.soft)) // 0.5
                HStack {
                    Text(L10n.Search.pagesCount(filteredPages.count))
                        .font(.caption)
                        .foregroundStyle(.appSecondary)
                    
                    if useAdvancedSearch {
                        Spacer()
                        Button(action: { showDiagnostics = true }) {
                            Label(L10n.Search.Diagnostics, systemImage: DesignTokens.Icons.info)
                                .font(.caption2)
                                .foregroundStyle(.appAccent)
                        }
                    } else {
                        Spacer()
                    }
                }
                .padding(.horizontal, DesignTokens.Spacing.standardPadding)
                .padding(.vertical, DesignTokens.Spacing.small)
                .background(Color.appBackground.opacity(DesignTokens.Opacity.prominent))
            }
        }
        .appTabToolbar(title: L10n.Search.title)
        .background(themeManager.pageBackground())
        .appAdaptiveSheet(item: $previewPage, preset: .large) { page in
            PagePreviewSheet(page: page)
        }
        .appAdaptiveSheet(isPresented: $showDiagnostics, preset: .large) {
            if let diag = searchStore.lastSearchDiagnostic {
                SearchDiagnosticSheet(info: diag)
            }
        }
    }

    // MARK: - 宽画布双栏即时预览与 RAG 召回诊断工作台（macOS / iPadOS 横屏）

    private var activeWidePreviewPage: KnowledgePage? {
        SearchWorkbenchCursor.resolveSelectedPage(currentID: selectedPreviewPageID, in: filteredPages)
    }

    private var wideSearchSplitView: some View {
        AdaptiveSplitPane(
            persistenceKey: FeatureConstants.WorkspaceV2.SplitPersistenceKey.search,
            minLeadingWidth: FeatureConstants.WorkspaceV2.splitMinWidth,
            defaultLeadingWidth: FeatureConstants.WorkspaceV2.splitDefaultWidth,
            maxLeadingWidth: FeatureConstants.WorkspaceV2.splitMaxWidth
        ) {
            ScrollView {
                LazyVStack(spacing: DesignTokens.Spacing.small) {
                    ForEach(filteredPages) { page in
                        let isSelected = activeWidePreviewPage?.id == page.id
                        Button {
                            selectedPreviewPageID = page.id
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
                    }
                }
                .padding(DesignTokens.Spacing.medium)
            }
            .onKeyPress(.upArrow) { moveWideSelection(delta: -1) }
            .onKeyPress(.downArrow) { moveWideSelection(delta: 1) }
            .onKeyPress(.return) {
                if let page = activeWidePreviewPage {
                    router.navigate(to: .pageDetail(id: page.id))
                    return .handled
                }
                return .ignored
            }
        } trailing: {
            widePreviewAndDiagnosticsPane
        }
    }

    private func moveWideSelection(delta: Int) -> KeyPress.Result {
        let pages = filteredPages
        let currentIndex = pages.firstIndex(where: { $0.id == activeWidePreviewPage?.id }) ?? 0
        guard let next = SearchWorkbenchCursor.clampIndex(current: currentIndex, delta: delta, count: pages.count) else {
            return .ignored
        }
        selectedPreviewPageID = pages[next].id
        return .handled
    }

    private var widePreviewAndDiagnosticsPane: some View {
        VStack(spacing: .zero) {
            HStack(spacing: DesignTokens.Spacing.medium) {
                Picker("", selection: $rightPaneTab) {
                    Text(L10n.Common.Workspace.contentPreview).tag(RightPaneTab.preview)
                    Text(L10n.Common.Workspace.ragDiagnostics).tag(RightPaneTab.diagnostics)
                }
                .pickerStyle(.segmented)
                .frame(maxWidth: DesignTokens.Spacing.Sidebar.popoverDefaultWidth)

                Spacer()

                if let page = activeWidePreviewPage {
                    Button {
                        router.navigate(to: .pageDetail(id: page.id))
                    } label: {
                        Label(L10n.Common.Workspace.openFullPage, systemImage: DesignTokens.Icons.forward)
                            .font(.caption.weight(.medium))
                    }
                    .buttonStyle(.borderedProminent)
                }
            }
            .padding(.horizontal, DesignTokens.Spacing.standardPadding)
            .padding(.top, DesignTokens.Spacing.small)
            .padding(.bottom, DesignTokens.Spacing.tiny)

            Divider()

            if rightPaneTab == .diagnostics {
                inlineDiagnosticsPane
            } else if let page = activeWidePreviewPage {
                ScrollView {
                    VStack(alignment: .leading, spacing: DesignTokens.Spacing.medium) {
                        Text(page.title)
                            .font(.title2.weight(.bold))
                            .foregroundStyle(.appText)
                        HStack(spacing: DesignTokens.Spacing.small) {
                            Label(page.pageType.displayName, systemImage: page.pageType.icon)
                                .font(.caption.weight(.medium))
                                .padding(.horizontal, DesignTokens.Spacing.small)
                                .padding(.vertical, DesignTokens.Spacing.atomic)
                                .background(Color.fromModelColorName(page.pageType.colorName).opacity(DesignTokens.Opacity.subtle))
                                .foregroundStyle(Color.fromModelColorName(page.pageType.colorName))
                                .clipShape(Capsule())
                            Text(page.updatedAt.formatted(date: .numeric, time: .shortened))
                                .font(.caption)
                                .foregroundStyle(.appSecondary)
                        }
                        Divider()
                        MarkdownRendererView(
                            content: page.content,
                            isPrivate: page.isPrivate,
                            onLinkTap: { title in
                                if let target = store.pages.first(where: { $0.title == title }) {
                                    selectedPreviewPageID = target.id
                                }
                            }
                        )
                    }
                    .padding(DesignTokens.Spacing.standardPadding)
                    .frame(maxWidth: .infinity, alignment: .leading)
                }
            } else {
                AppEmptyState.simple(
                    icon: DesignTokens.Icons.search,
                    title: L10n.Common.Workspace.selectPageHint,
                    description: L10n.Search.noResultsHint
                )
                .frame(maxWidth: .infinity, maxHeight: .infinity)
            }
        }
    }

    @ViewBuilder
    private var inlineDiagnosticsPane: some View {
        if let diag = searchStore.lastSearchDiagnostic {
            ScrollView {
                VStack(alignment: .leading, spacing: DesignTokens.Spacing.medium) {
                    Text(L10n.Search.Diag.title)
                        .font(.headline)
                        .foregroundStyle(.appText)
                    HStack(spacing: DesignTokens.Spacing.medium) {
                        diagnosticMetricCard(title: L10n.Search.Diag.ftsEngine, value: "\(diag.ftsCount)", color: Color.theme.blue)
                        diagnosticMetricCard(title: L10n.Search.Diag.vectorEngine, value: "\(diag.vectorCount)", color: Color.theme.purple)
                        diagnosticMetricCard(title: L10n.Search.Diag.originalQuery, value: diag.query, color: Color.appAccent)
                    }
                    if !diag.rewrittenQuery.isEmpty && diag.rewrittenQuery != diag.query {
                        VStack(alignment: .leading, spacing: DesignTokens.Spacing.tiny) {
                            Text(L10n.Search.Diag.rewrittenQuery)
                                .font(.caption.weight(.semibold))
                                .foregroundStyle(Color.theme.purple)
                            Text(diag.rewrittenQuery)
                                .font(.subheadline)
                                .foregroundStyle(.appText)
                        }
                        .padding(DesignTokens.Spacing.medium)
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .background(Color.appCard)
                        .clipShape(RoundedRectangle(cornerRadius: DesignTokens.Spacing.cardRadius))
                    }
                }
                .padding(DesignTokens.Spacing.standardPadding)
            }
        } else {
            AppEmptyState.simple(
                icon: DesignTokens.Icons.info,
                title: L10n.Search.Diagnostics,
                description: L10n.Search.noResultsHint
            )
            .frame(maxWidth: .infinity, maxHeight: .infinity)
        }
    }

    private func diagnosticMetricCard(title: String, value: String, color: Color) -> some View {
        VStack(alignment: .leading, spacing: DesignTokens.Spacing.tiny) {
            Text(title)
                .font(.caption)
                .foregroundStyle(.appSecondary)
            Text(value)
                .font(.headline.weight(.bold))
                .foregroundStyle(color)
                .lineLimit(1)
        }
        .padding(DesignTokens.Spacing.medium)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(Color.appCard)
        .clipShape(RoundedRectangle(cornerRadius: DesignTokens.Spacing.cardRadius))
    }
    
    private func runAdvancedSearch() {
        if useAdvancedSearch {
            withAnimation {
                useAdvancedSearch = false
                advancedResults = []
                searchStore.clearAll()
            }
            return
        }
        
        HapticFeedback.shared.trigger(.selection)
        Task {
            // 注意：SearchStore 内部已经处理了 isSearching 状态
            let results = await searchStore.performAdvancedSearch(query: searchText)
            await MainActor.run {
                withAnimation {
                    self.advancedResults = results
                    self.useAdvancedSearch = true
                }
            }
        }
    }
    
    private var filterStatusLabelColor: Color {
        filterStatus == nil ? .appSecondary : .appAccent
    }
    
    private var filterStatusBackgroundColor: Color {
        filterStatus == nil ? Color.appCard.opacity(DesignTokens.SystemOpacity.active) : Color.appAccent.opacity(DesignTokens.SystemOpacity.faint)
    }

    /// 筛选区竖向分隔线，消除 2 处重复的 Divider().frame().background() 链
    @ViewBuilder
    private func filterDivider() -> some View {
        Divider().frame(height: DesignTokens.IconSize.standard).background(Color.appBorder)
    }

    /// 筛选 Menu 的胶囊标签，消除 Status/Sort 两处重复的 HStack+padding+background+Capsule 链
    @ViewBuilder
    private func filterMenuLabel(icon: String, title: String, background: Color, foreground: Color) -> some View {
        HStack(spacing: DesignTokens.Spacing.tiny) {
            Image(systemName: icon)
                .font(.caption)
            Text(title)
                .font(.caption)
        }
        .padding(.horizontal, DesignTokens.SystemSpacing.elementLarge)
        .padding(.vertical, DesignTokens.SystemSpacing.small)
        .background(background)
        .clipShape(Capsule())
        .foregroundStyle(foreground)
    }
}

// MARK: - Filter Pill
struct FilterPill: View {
    let title: String
    var icon: String?
    var color: Color = .appAccent
    var accessibilityIdentifier: String?
    let isSelected: Bool
    let action: () -> Void
    @Environment(\.horizontalSizeClass) private var horizontalSizeClass

    /// 大屏幕下使用 body 字体（约 17pt），小屏幕用 subheadline（约 15pt）
    private var pillFont: Font {
        horizontalSizeClass == .regular ? .body : .subheadline
    }

    var body: some View {
        HStack(spacing: DesignTokens.SystemSpacing.small) { // 6
            if let icon = icon {
                Image(systemName: icon)
                    .font(horizontalSizeClass == .regular ? .subheadline : .caption)
            }
            Text(title)
                .font(pillFont.weight(isSelected ? .semibold : .regular))
        }
        .padding(.horizontal, DesignSystem.Chip.horizontalPadding)
        .padding(.vertical, DesignTokens.SystemSpacing.small) // 6
        .background(isSelected ? color.opacity(DesignTokens.Opacity.subtle) : Color.appCard.opacity(DesignTokens.Opacity.dim))
        .clipShape(Capsule())
        .foregroundStyle(isSelected ? color : .appSecondary)
        .contentShape(Capsule())
        .onTapGesture(perform: action)
        .accessibilityIdentifier(accessibilityIdentifier ?? title)
    }
}
