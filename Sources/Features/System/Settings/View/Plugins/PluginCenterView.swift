//
//  PluginCenterView.swift
//  ZhiYu
//
//  Created by Antigravity on 2026/05/23.
//  Copyright © 2026 WangChong. All rights reserved.
//
//  系统层级：[L3] 表现层
//  核心职责：构建 PluginCenter 界面的 UI 视图层组件，支持在插件中心展示各示意插件的独立专属图标。
//

import SwiftUI
import UFPCore
import Dependencies
import UFPDesignSystem

/// 插件中心 (Stub: 为未来生态预留位置)
struct PluginCenterView: View {
    @Environment(\.dismiss) private var dismiss
    @Environment(\.interfaceIdiom) private var idiom
    @Environment(\.isWideCanvas) private var isWideCanvas
    @Environment(Router.self) var router
    @Dependency(\.pluginRegistry) var registry
    @StateObject private var marketService: PluginMarketService

    @State private var selectedTab = 0
    @State private var searchText = ""
    @State private var isSafeModeOn = true
    @State private var showSafeModeWarning = false
    @State private var showFileImporter = false
    @State private var selectedCategory: String?
    @State private var selectedMarketPluginID: String?
    @State private var selectedLocalPluginID: String?

    /// 初始化插件中心视图，注入 PluginMarketService 依赖
    init() {
        @Dependency(\.pluginRegistry) var registry: PluginRegistry
        _marketService = StateObject(wrappedValue: PluginMarketService(registry: registry))
    }

    var body: some View {
        VStack(spacing: 0) {
            // 1. 高级搜索与筛选头部
            headerSection
            
            // 分类筛选 Chip 药丸栏
            categoryPillsSection
                .padding(.top, DesignTokens.Spacing.tiny)

            // 分段切换：插件市场 / 我的插件
            Picker("", selection: $selectedTab) {
                Text(L10n.Plugin.marketTitle).tag(0)
                Text(L10n.Plugin.myPlugins).tag(1)
            }
            .labelsHidden()
            .segmentedPickerStyleIfAvailable()
            .padding(.horizontal)
            .padding(.vertical, DesignTokens.Spacing.small)

            if isWideCanvas {
                Divider()
                if hasWideSelection {
                    AdaptiveSplitPane(
                        persistenceKey: FeatureConstants.WorkspaceV2.SplitPersistenceKey.pluginCenter,
                        minLeadingWidth: FeatureConstants.WorkspaceV2.splitMinWidth,
                        defaultLeadingWidth: FeatureConstants.WorkspaceV2.splitDefaultWidth,
                        maxLeadingWidth: FeatureConstants.WorkspaceV2.splitMaxWidth
                    ) {
                        ScrollView {
                            Group {
                                if selectedTab == 0 {
                                    marketSection
                                } else {
                                    myPluginsSection
                                }
                            }
                            .padding(.top, DesignTokens.Spacing.small)
                            .frame(maxWidth: .infinity, alignment: .leading)
                        }
                    } trailing: {
                        wideDetailPane
                    }
                } else {
                    ScrollView {
                        Group {
                            if selectedTab == 0 {
                                marketSection
                            } else {
                                myPluginsSection
                            }
                        }
                        .padding(.top, DesignTokens.Spacing.small)
                        .frame(maxWidth: .infinity, alignment: .leading)
                    }
                }
            } else {
                // 内容主体
                ScrollView {
                    Group {
                        if selectedTab == 0 {
                            marketSection
                        } else {
                            myPluginsSection
                        }
                    }
                    .frame(maxWidth: .infinity, alignment: .leading)
                }
            }
        }
        .id(router.languageForceUpdate)
        .appImmersiveNavigation(title: L10n.Plugin.centerTitle)
        .task {
            await marketService.fetchPlugins()
        }
        .skipOnWatch { $0.fileImporter(isPresented: $showFileImporter, allowedContentTypes: [.item]) { _ in
            // 处理文件选择结果
        } }
        .confirmationDialog(
            L10n.Plugin.safeModeWarningTitle,
            isPresented: $showSafeModeWarning,
            titleVisibility: .visible
        ) {
            Button(L10n.Plugin.safeModeTurnOff, role: .destructive) {
                isSafeModeOn = false
                HapticFeedback.shared.trigger(.warning)
            }
            Button(L10n.Common.cancel, role: .cancel) {
                isSafeModeOn = true
            }
        } message: {
            Text(L10n.Plugin.safeModeWarningMessage)
        }
        .toolbar {
            if idiom != .mac {
                ToolbarItem(placement: .confirmationAction) {
                    Button(L10n.Common.done) {
                        dismiss()
                    }
                }
            }
        }
    }
    
    /// 头部筛选栏
    private var headerSection: some View {
        VStack(spacing: DesignTokens.Spacing.standardPadding) {
            // 搜索框：玻璃拟态
            HStack {
                Image(systemName: DesignTokens.Icons.search)
                    .foregroundStyle(.appAccent)
                TextField(L10n.Plugin.searchPlaceholder, text: $searchText)
                    .textFieldStyle(.plain)
            }
            .cardStyle(horizontalPadding: DesignTokens.Spacing.medium, verticalPadding: DesignTokens.Spacing.medium, backgroundOpacity: DesignTokens.Opacity.solid, cornerRadius: DesignTokens.SystemRadius.card)
            .overlay(RoundedRectangle(cornerRadius: DesignTokens.SystemRadius.card).stroke(Color.appBorder.opacity(DesignTokens.SystemOpacity.disabled), lineWidth: DesignTokens.SystemStroke.hairline))
            
            // 安全模式与加载按钮
            HStack(spacing: DesignTokens.Spacing.large) {
                // 安全模式切换
                HStack(spacing: DesignTokens.Spacing.small) {
                    Image(systemName: isSafeModeOn ? DesignTokens.Icons.shieldFill : DesignTokens.Icons.shieldSlash)
                        .font(.subheadline.bold())
                        .foregroundStyle(.appAccent)
                    
                    Text(L10n.Plugin.safeModeTitle)
                        .font(.subheadline.bold())
                        .foregroundStyle(.appText)
                        .lineLimit(1)
                    
                    Toggle("", isOn: Binding(
                        get: { isSafeModeOn },
                        set: { newValue in
                            if !newValue {
                                showSafeModeWarning = true
                            } else {
                                isSafeModeOn = true
                            }
                        }
                    ))
                    .labelsHidden()
                    .controlSize(.mini)
                    .tint(.appAccent)
                }
                
                // 加载本地插件 Action
                Button(action: {
                    HapticFeedback.shared.trigger(.selection)
                    showFileImporter = true
                }) {
                    Label(L10n.Plugin.local.mount, systemImage: DesignTokens.Icons.plusCircle)
                        .font(.subheadline.bold())
                        .foregroundStyle(.appAccent)
                }
                
                Spacer() // 靠左对齐
            }
            .padding(.top, DesignTokens.Spacing.tiny)
        }
        .commonContentPadding(horizontal: DesignTokens.Spacing.standardPadding, vertical: DesignTokens.Spacing.standardPadding)
        .background(Color.clear)
    }
    
    private var filteredLocalPlugins: [any KnowledgePlugin] {
        registry.plugins.filter { plugin in
            matchesSearch(plugin.manifest.name) && matchesCategory(plugin.manifest.category)
        }
    }

    private var filteredMarketPlugins: [MarketPlugin] {
        marketService.availablePlugins.filter { plugin in
            matchesSearch(plugin.name) && matchesCategory(plugin.category)
        }
    }

    private var hasWideSelection: Bool {
        if selectedTab == 0 {
            return selectedMarketPluginID.flatMap { id in
                filteredMarketPlugins.contains { $0.id == id }
            } ?? false
        }
        return selectedLocalPluginID.flatMap { id in
            filteredLocalPlugins.contains { $0.manifest.id == id }
        } ?? false
    }

    private var wideGridColumns: [GridItem] {
        [GridItem(.adaptive(minimum: DesignSystem.Vault.gridCardMin, maximum: DesignSystem.Vault.gridCardMax), spacing: DesignTokens.Spacing.standardPadding)]
    }

    @ViewBuilder
    private var wideDetailPane: some View {
        ZStack(alignment: .topTrailing) {
            if selectedTab == 0, let plugin = filteredMarketPlugins.first(where: { $0.id == selectedMarketPluginID }) {
                PluginDetailView(plugin: plugin, marketService: marketService)
                    .id(plugin.id)
            } else if selectedTab == 1, let plugin = filteredLocalPlugins.first(where: { $0.manifest.id == selectedLocalPluginID }) {
                LocalPluginDetailView(manifest: plugin.manifest)
                    .id(plugin.manifest.id)
            }

            Button {
                if selectedTab == 0 {
                    selectedMarketPluginID = nil
                } else {
                    selectedLocalPluginID = nil
                }
            } label: {
                Image(systemName: DesignTokens.Icons.xmarkCircle)
                    .font(.title3)
                    .foregroundStyle(.appSecondary)
            }
            .buttonStyle(.plain)
            .padding(DesignTokens.Spacing.medium)
            .accessibilityLabel(L10n.Common.close)
        }
    }

    /// 本地已启用/已安装的插件列表区域
    private var myPluginsSection: some View {
        VStack(alignment: .leading, spacing: DesignTokens.Spacing.widePadding) {
            let filtered = filteredLocalPlugins

            if !filtered.isEmpty {
                Text(L10n.Plugin.Status.enabled)
                    .font(.caption.bold())
                    .foregroundStyle(.appSecondary)
                    .padding(.horizontal)

                let cards = ForEach(filtered, id: \.manifest.id) { plugin in
                    let isSelected = isWideCanvas && selectedLocalPluginID == plugin.manifest.id
                    let card = PluginCard(
                        name: plugin.manifest.name,
                        version: plugin.manifest.version,
                        icon: localIconName(for: plugin.manifest.id),
                        pluginID: plugin.manifest.id,
                        source: determineSource(for: plugin.manifest.id),
                        isLocal: true,
                        isSelected: isSelected
                    )
                    if isWideCanvas {
                        Button {
                            selectedLocalPluginID = plugin.manifest.id
                        } label: {
                            card
                        }
                        .buttonStyle(.plain)
                    } else {
                        NavigationLink {
                            LocalPluginDetailView(manifest: plugin.manifest)
                        } label: {
                            card
                        }
                    }
                }
                if isWideCanvas && !hasWideSelection {
                    LazyVGrid(columns: wideGridColumns, spacing: DesignTokens.Spacing.standardPadding) {
                        cards
                    }
                    .padding(.horizontal)
                } else {
                    cards
                        .padding(.horizontal)
                }
            } else if searchText.isEmpty {
                if selectedCategory != nil && !registry.plugins.isEmpty {
                    AppEmptyState.simple(
                        icon: DesignTokens.Icons.pluginOutline,
                        title: L10n.Plugin.noPluginsInCategory,
                        description: L10n.Plugin.noPluginsInCategoryHint
                    )
                    .padding(.vertical, DesignTokens.Spacing.giant)
                } else {
                    AppEmptyState.simple(
                        icon: DesignTokens.Icons.pluginOutline,
                        title: L10n.Plugin.noPlugins,
                        description: L10n.Plugin.noPluginsHint
                    )
                    .padding(.vertical, DesignTokens.Spacing.giant)
                }
            } else {
                AppEmptyState.simple(
                    icon: DesignTokens.Icons.search,
                    title: L10n.Plugin.noResults,
                    description: L10n.Plugin.noResultsHint
                )
                .padding(.vertical, DesignTokens.Spacing.giant)
            }
        }
    }
    
    /// 远端/社区插件市场的插件列表区域
    private var marketSection: some View {
        VStack(alignment: .leading, spacing: DesignTokens.Spacing.standardPadding) {
            if marketService.isLoading {
                ProgressView()
                    .padding(.top, DesignSystem.Gallery.splashIconSize - DesignTokens.Spacing.tightPadding)
                    .frame(maxWidth: .infinity)
            } else {
                if let errorMessage = marketService.errorMessage {
                    AppEmptyState.withAction(
                        icon: DesignTokens.Icons.wifiSlash,
                        title: L10n.Plugin.market.connectionError,
                        description: errorMessage,
                        actionLabel: L10n.Shared.retryButton,
                        actionIcon: DesignTokens.Icons.arrowClockwise
                    ) {
                        Task {
                            await marketService.fetchPlugins()
                        }
                    }
                    .padding(.vertical, DesignTokens.Spacing.giant)
                } else {
                    let filtered = filteredMarketPlugins

                    if filtered.isEmpty {
                        AppEmptyState.simple(
                            icon: DesignTokens.Icons.storefront,
                            title: L10n.Plugin.market.empty,
                            description: L10n.Plugin.market.emptyHint
                        )
                        .padding(.vertical, DesignTokens.Spacing.giant)
                    } else {
                        let cards = ForEach(filtered) { p in
                            let isSelected = isWideCanvas && selectedMarketPluginID == p.id
                            let card = PluginCard(
                                name: p.name,
                                version: p.version,
                                author: p.author,
                                downloads: p.downloads,
                                rating: p.rating,
                                icon: p.icon,
                                pluginID: p.id,
                                source: .community,
                                isSelected: isSelected,
                                marketPlugin: p,
                                marketService: marketService
                            )
                            if isWideCanvas {
                                Button {
                                    selectedMarketPluginID = p.id
                                } label: {
                                    card
                                }
                                .buttonStyle(.plain)
                            } else {
                                NavigationLink(destination: PluginDetailView(plugin: p, marketService: marketService)) {
                                    card
                                }
                            }
                        }
                        if isWideCanvas && !hasWideSelection {
                            LazyVGrid(columns: wideGridColumns, spacing: DesignTokens.Spacing.standardPadding) {
                                cards
                            }
                            .padding(.horizontal)
                        } else {
                            cards
                                .padding(.horizontal)
                        }
                    }
                }
            }
        }
    }

    /// 根据本地已安装插件 ID 的特征动态匹配合适的功能性 SF Symbol 图标，保证各示意插件图标各具特色
    private func localIconName(for id: String) -> String {
        PluginIconResolver.localIconName(for: id)
    }

    /// 动态研判已安装插件的真实来源属性。
    /// - 市场列表已加载且匹配到 → `.community`
    /// - 市场列表已加载但未匹配 → `.local`
    /// - 市场列表未加载（空且未在加载中）→ `.unknown`，避免误判
    private func determineSource(for pluginID: String) -> PluginSource {
        if marketService.availablePlugins.isEmpty && !marketService.isLoading {
            return .unknown
        }
        let isMarket = marketService.availablePlugins.contains { marketPlugin in
            pluginID == marketPlugin.id || pluginID.hasSuffix("." + marketPlugin.id)
        }
        return isMarket ? .community : .local
    }

    /// 通用搜索匹配：空搜索词时返回 true，否则执行大小写不敏感包含匹配
    private func matchesSearch(_ name: String) -> Bool {
        searchText.isEmpty || name.localizedCaseInsensitiveContains(searchText)
    }

    /// 通用分类匹配：无选中分类时返回 true，"other" 分类匹配 nil 和 "other"，其余精确匹配
    private func matchesCategory(_ category: String?) -> Bool {
        guard let sel = selectedCategory else { return true }
        if sel == PluginConstants.Category.other {
            return category == nil || category == PluginConstants.Category.other
        }
        return category == sel
    }

    private var categoryPillsSection: some View {
        ScrollView(.horizontal, showsIndicators: false) {
            HStack(spacing: DesignTokens.Spacing.small) {
                categoryPill(title: L10n.Plugin.Category.all, category: nil)
                categoryPill(title: L10n.Plugin.Category.efficiency, category: PluginConstants.Category.efficiency)
                categoryPill(title: L10n.Plugin.Category.social, category: PluginConstants.Category.social)
                categoryPill(title: L10n.Plugin.Category.reading, category: PluginConstants.Category.reading)
                categoryPill(title: L10n.Plugin.Category.other, category: PluginConstants.Category.other)
            }
            .padding(.horizontal)
            .padding(.vertical, DesignTokens.Spacing.tiny)
        }
    }
    
    private func categoryPill(title: String, category: String?) -> some View {
        let isSelected = selectedCategory == category
        return Text(title)
            .font(.caption.bold())
            .padding(.horizontal, DesignTokens.SystemSpacing.medium)
            .padding(.vertical, DesignTokens.SystemSpacing.small)
            .background(isSelected ? Color.appAccent : Color.appCard.opacity(DesignTokens.Opacity.dim))
            .foregroundColor(isSelected ? .white : .appText)
            .clipShape(Capsule())
            .overlay(
                Capsule()
                    .stroke(isSelected ? Color.clear : Color.appBorder.opacity(DesignTokens.Opacity.prominent), lineWidth: DesignTokens.SystemStroke.hairline)
            )
            .onTapGesture {
                HapticFeedback.shared.trigger(.selection)
                withAnimation {
                    selectedCategory = category
                }
            }
    }
}
