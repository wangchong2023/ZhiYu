//
//  PluginCenterView+Sections.swift
//  ZhiYu
//
//  Created by Antigravity on 2026/12/07.
//  Copyright © 2026 WangChong. All rights reserved.
//
//  系统层级：[L3] 表现层
//  核心职责：承载 PluginCenterView 的市场/本地插件列表网格、分类筛选胶囊条与过滤辅助逻辑。
//

import SwiftUI
import UFPCore
import UFPDesignSystem

extension PluginCenterView {
    // MARK: - 列表数据与网格

    var filteredLocalPlugins: [any KnowledgePlugin] {
        registry.plugins.filter { plugin in
            matchesSearch(plugin.manifest.name, summary: plugin.manifest.description)
        }
    }

    var filteredMarketPlugins: [MarketPlugin] {
        marketService.availablePlugins.filter { plugin in
            matchesSearch(plugin.name, summary: plugin.description) && matchesCategory(plugin.category)
        }
    }

    var wideGridColumns: [GridItem] {
        [GridItem(.adaptive(minimum: FeatureConstants.WorkspaceV2.splitMinWidth), spacing: DesignTokens.Spacing.standardPadding)]
    }

    /// 本地已启用/已安装的插件列表区域
    var myPluginsSection: some View {
        VStack(alignment: .leading, spacing: DesignTokens.Spacing.medium) {
            let filtered = filteredLocalPlugins

            if !filtered.isEmpty {
                Text(L10n.Plugin.Status.enabled)
                    .font(.caption.bold())
                    .foregroundStyle(.appSecondary)
                    .padding(.horizontal, DesignTokens.Spacing.standardPadding)

                let cards = ForEach(filtered, id: \.manifest.id) { plugin in
                    let card = PluginCard(
                        name: plugin.manifest.name,
                        version: plugin.manifest.version,
                        summary: plugin.manifest.description,
                        author: plugin.manifest.author,
                        icon: localIconName(for: plugin.manifest.id),
                        pluginID: plugin.manifest.id,
                        source: determineSource(for: plugin.manifest.id),
                        isLocal: true
                    )
                    if isWideCanvas {
                        Button {
                            presentedLocalManifest = IdentifiedPluginManifest(manifest: plugin.manifest)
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
                if isWideCanvas {
                    LazyVGrid(columns: wideGridColumns, spacing: DesignTokens.Spacing.standardPadding) {
                        cards
                    }
                    .padding(.horizontal, DesignTokens.Spacing.standardPadding)
                } else {
                    cards
                        .padding(.horizontal, DesignTokens.Spacing.standardPadding)
                }
            } else if searchText.isEmpty {
                AppEmptyState.withAction(
                    icon: DesignTokens.Icons.pluginOutline,
                    title: L10n.Plugin.noPlugins,
                    description: L10n.Plugin.noPluginsHint,
                    actionLabel: L10n.Plugin.marketTitle,
                    actionIcon: DesignTokens.Icons.storefront
                ) {
                    withAnimation(.appStandard) {
                        selectedTab = 0
                    }
                }
                .frame(maxWidth: .infinity)
                .padding(.vertical, DesignTokens.Spacing.giant)
            } else {
                AppEmptyState.simple(
                    icon: DesignTokens.Icons.search,
                    title: L10n.Plugin.noResults,
                    description: L10n.Plugin.noResultsHint
                )
                .frame(maxWidth: .infinity)
                .padding(.vertical, DesignTokens.Spacing.giant)
            }
        }
    }

    /// 远端/社区插件市场的插件列表区域
    var marketSection: some View {
        VStack(alignment: .leading, spacing: DesignTokens.Spacing.standardPadding) {
            if marketService.isLoading {
                ProgressView()
                    .padding(.top, DesignSystem.Gallery.splashIconSize - DesignTokens.Spacing.tightPadding)
                    .frame(maxWidth: .infinity)
            } else if let errorMessage = marketService.errorMessage {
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
                .frame(maxWidth: .infinity)
                .padding(.vertical, DesignTokens.Spacing.giant)
            } else {
                let filtered = filteredMarketPlugins

                if filtered.isEmpty {
                    AppEmptyState.simple(
                        icon: DesignTokens.Icons.storefront,
                        title: L10n.Plugin.market.empty,
                        description: L10n.Plugin.market.emptyHint
                    )
                    .frame(maxWidth: .infinity)
                    .padding(.vertical, DesignTokens.Spacing.giant)
                } else {
                    let cards = ForEach(filtered) { plugin in
                        let card = PluginCard(
                            name: plugin.name,
                            version: plugin.version,
                            summary: plugin.description,
                            author: plugin.author,
                            downloads: plugin.downloads,
                            rating: plugin.rating,
                            icon: plugin.icon,
                            pluginID: plugin.id,
                            source: .community,
                            marketPlugin: plugin,
                            marketService: marketService
                        )
                        if isWideCanvas {
                            Button {
                                presentedMarketPlugin = plugin
                            } label: {
                                card
                            }
                            .buttonStyle(.plain)
                        } else {
                            NavigationLink(destination: PluginDetailView(plugin: plugin, marketService: marketService)) {
                                card
                            }
                        }
                    }
                    if isWideCanvas {
                        LazyVGrid(columns: wideGridColumns, spacing: DesignTokens.Spacing.standardPadding) {
                            cards
                        }
                        .padding(.horizontal, DesignTokens.Spacing.standardPadding)
                    } else {
                        cards
                            .padding(.horizontal, DesignTokens.Spacing.standardPadding)
                    }
                }
            }
        }
    }

    // MARK: - 分类筛选条

    struct CategoryDescriptor {
        let title: String
        let icon: String
        let key: String?
    }

    var categoryDescriptors: [CategoryDescriptor] {
        [
            CategoryDescriptor(title: L10n.Plugin.Category.all, icon: DesignTokens.Icons.storefront, key: nil),
            CategoryDescriptor(title: L10n.Plugin.Category.efficiency, icon: DesignTokens.Icons.boltFill, key: PluginConstants.Category.efficiency),
            CategoryDescriptor(title: L10n.Plugin.Category.reading, icon: DesignTokens.Icons.booksVerticalFill, key: PluginConstants.Category.reading),
            CategoryDescriptor(title: L10n.Plugin.Category.social, icon: DesignTokens.Icons.bubbleLeftAndRight, key: PluginConstants.Category.social),
            CategoryDescriptor(title: L10n.Plugin.Category.other, icon: DesignTokens.Icons.puzzlepieceExtensionFill, key: PluginConstants.Category.other)
        ]
    }

    func categoryCount(for key: String?) -> Int {
        guard let key else { return marketService.availablePlugins.count }
        return marketService.availablePlugins.filter { plugin in
            if key == PluginConstants.Category.other {
                return plugin.category == nil || plugin.category == PluginConstants.Category.other
            }
            return plugin.category == key
        }.count
    }

    var categoryPillsSection: some View {
        ScrollView(.horizontal, showsIndicators: false) {
            HStack(spacing: DesignTokens.Spacing.small) {
                ForEach(categoryDescriptors, id: \.title) { item in
                    let count = categoryCount(for: item.key)
                    if item.key == nil || marketService.availablePlugins.isEmpty || count > .zero {
                        categoryPill(item: item, count: count)
                    }
                }
            }
            .padding(.horizontal, DesignTokens.Spacing.standardPadding)
            .padding(.bottom, DesignTokens.Spacing.small)
        }
    }

    func categoryPill(item: CategoryDescriptor, count: Int) -> some View {
        let isSelected = selectedCategory == item.key
        return HStack(spacing: DesignTokens.Spacing.tiny) {
            Image(systemName: item.icon)
                .font(.caption2)
            Text(item.title)
                .font(.caption.weight(.semibold))
            if count > .zero {
                Text("\(count)")
                    .font(.caption2.monospacedDigit())
                    .foregroundStyle(isSelected ? Color.theme.white.opacity(DesignTokens.Opacity.prominent) : .appSecondary)
            }
        }
        .padding(.horizontal, DesignTokens.SystemSpacing.medium)
        .padding(.vertical, DesignTokens.SystemSpacing.small)
        .background(isSelected ? Color.appAccent : Color.appCard.opacity(DesignTokens.Opacity.dim))
        .foregroundStyle(isSelected ? .white : .appText)
        .clipShape(Capsule())
        .overlay(
            Capsule()
                .stroke(isSelected ? Color.clear : Color.appBorder.opacity(DesignTokens.Opacity.prominent), lineWidth: DesignTokens.SystemStroke.hairline)
        )
        .onTapGesture {
            HapticFeedback.shared.trigger(.selection)
            withAnimation(.appStandard) {
                selectedCategory = item.key
            }
        }
    }

    // MARK: - 辅助方法

    func localIconName(for id: String) -> String {
        PluginIconResolver.localIconName(for: id)
    }

    func determineSource(for pluginID: String) -> PluginSource {
        if marketService.availablePlugins.isEmpty && !marketService.isLoading {
            return .unknown
        }
        let isMarket = marketService.availablePlugins.contains { marketPlugin in
            pluginID == marketPlugin.id || pluginID.hasSuffix("." + marketPlugin.id)
        }
        return isMarket ? .community : .local
    }

    func matchesSearch(_ name: String, summary: String) -> Bool {
        searchText.isEmpty
            || name.localizedCaseInsensitiveContains(searchText)
            || summary.localizedCaseInsensitiveContains(searchText)
    }

    func matchesCategory(_ category: String?) -> Bool {
        guard let sel = selectedCategory else { return true }
        if sel == PluginConstants.Category.other {
            return category == nil || category == PluginConstants.Category.other
        }
        return category == sel
    }
}
