//
//  PluginCenterView.swift
//  ZhiYu
//
//  Created by Antigravity on 2026/05/23.
//  Copyright © 2026 WangChong. All rights reserved.
//
//  系统层级：[L3] 表现层
//  核心职责：构建 App Store 风格的插件中心视图（精简双层头部、带计数分类条、精选横幅、自适应网格卡片与详情弹窗）。
//

import SwiftUI
import UFPCore
import Dependencies
import UFPDesignSystem

/// 本地插件详情弹窗的可识别包装
private struct IdentifiedPluginManifest: Identifiable {
    var id: String { manifest.id }
    let manifest: PluginManifest
}

/// 插件中心视图（支持插件市场与本地已安装插件管理）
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
    @State private var presentedMarketPlugin: MarketPlugin?
    @State private var presentedLocalManifest: IdentifiedPluginManifest?

    private static let featuredSummaryLineLimit = 2
    private static let widePickerWidth: CGFloat = DesignTokens.Spacing.Sidebar.macCompactWidth

    /// 初始化插件中心视图，注入 PluginMarketService 依赖
    init() {
        @Dependency(\.pluginRegistry) var registry: PluginRegistry
        _marketService = StateObject(wrappedValue: PluginMarketService(registry: registry))
    }

    var body: some View {
        VStack(spacing: .zero) {
            // 1. 顶部精简工具栏（宽屏单行收口，移动端双行紧凑）
            topHeaderBar

            // 2. 分类胶囊筛选条（仅插件市场展示，带图标与动态计数）
            if selectedTab == 0 {
                categoryPillsSection
            }

            Divider()
                .opacity(DesignTokens.Opacity.dim)

            // 3. 主内容区（全宽自适应网格 / 单栏居中空态）
            ScrollView {
                VStack(alignment: .leading, spacing: DesignTokens.Spacing.standardPadding) {
                    if selectedTab == 0 {
                        if let featured = featuredPlugin {
                            featuredBanner(for: featured)
                        }
                        marketSection
                    } else {
                        myPluginsSection
                    }
                }
                .padding(.vertical, DesignTokens.Spacing.standardPadding)
                .frame(maxWidth: .infinity, alignment: .leading)
            }
        }
        .id(router.languageForceUpdate)
        .appImmersiveNavigation(title: L10n.Plugin.centerTitle)
        .task {
            await marketService.fetchPlugins()
        }
        .appAdaptiveSheet(item: $presentedMarketPlugin, preset: .standard) { plugin in
            NavigationStack {
                PluginDetailView(plugin: plugin, marketService: marketService)
                    .toolbar {
                        ToolbarItem(placement: .cancellationAction) {
                            Button(L10n.Common.close) {
                                presentedMarketPlugin = nil
                            }
                        }
                    }
            }
        }
        .appAdaptiveSheet(item: $presentedLocalManifest, preset: .standard) { item in
            NavigationStack {
                LocalPluginDetailView(manifest: item.manifest)
                    .toolbar {
                        ToolbarItem(placement: .cancellationAction) {
                            Button(L10n.Common.close) {
                                presentedLocalManifest = nil
                            }
                        }
                    }
            }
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

    // MARK: - 顶部工具栏

    @ViewBuilder
    private var topHeaderBar: some View {
        if isWideCanvas {
            HStack(spacing: DesignTokens.Spacing.medium) {
                tabSegmentedPicker
                    .frame(width: Self.widePickerWidth)

                searchField

                safeModeControl
                mountLocalButton
            }
            .padding(.horizontal, DesignTokens.Spacing.standardPadding)
            .padding(.vertical, DesignTokens.Spacing.medium)
        } else {
            VStack(spacing: DesignTokens.Spacing.small) {
                searchField
                HStack(spacing: DesignTokens.Spacing.medium) {
                    safeModeControl
                    Spacer()
                    mountLocalButton
                }
                tabSegmentedPicker
            }
            .padding(.horizontal, DesignTokens.Spacing.standardPadding)
            .padding(.vertical, DesignTokens.Spacing.small)
        }
    }

    private var tabSegmentedPicker: some View {
        Picker("", selection: $selectedTab) {
            Text(L10n.Plugin.marketTitle).tag(0)
            Text(L10n.Plugin.myPlugins).tag(1)
        }
        .labelsHidden()
        .segmentedPickerStyleIfAvailable()
    }

    private var searchField: some View {
        HStack(spacing: DesignTokens.Spacing.small) {
            Image(systemName: DesignTokens.Icons.search)
                .foregroundStyle(.appAccent)
            TextField(L10n.Plugin.searchPlaceholder, text: $searchText)
                .textFieldStyle(.plain)
        }
        .cardStyle(
            horizontalPadding: DesignTokens.Spacing.medium,
            verticalPadding: DesignTokens.Spacing.tightPadding,
            backgroundOpacity: DesignTokens.Opacity.solid,
            cornerRadius: DesignTokens.SystemRadius.card
        )
        .overlay(
            RoundedRectangle(cornerRadius: DesignTokens.SystemRadius.card, style: .continuous)
                .stroke(Color.appBorder.opacity(DesignTokens.SystemOpacity.disabled), lineWidth: DesignTokens.SystemStroke.hairline)
        )
    }

    private var safeModeControl: some View {
        HStack(spacing: DesignTokens.Spacing.tiny) {
            Image(systemName: isSafeModeOn ? DesignTokens.Icons.shieldFill : DesignTokens.Icons.shieldSlash)
                .font(.caption.bold())
                .foregroundStyle(isSafeModeOn ? Color.appAccent : Color.theme.orange)

            Text(L10n.Plugin.safeModeTitle)
                .font(.caption.weight(.semibold))
                .foregroundStyle(.appText)
                .lineLimit(1)
                .fixedSize(horizontal: true, vertical: false)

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
        .padding(.horizontal, DesignTokens.Spacing.small)
        .padding(.vertical, DesignTokens.Spacing.tiny)
        .background(Color.appCard.opacity(DesignTokens.Opacity.solid))
        .clipShape(Capsule())
        .overlay(
            Capsule()
                .stroke(Color.appBorder.opacity(DesignTokens.Opacity.prominent), lineWidth: DesignTokens.SystemStroke.hairline)
        )
    }

    private var mountLocalButton: some View {
        Button {
            HapticFeedback.shared.trigger(.selection)
            showFileImporter = true
        } label: {
            Label(L10n.Plugin.local.mount, systemImage: DesignTokens.Icons.plusCircle)
                .font(.caption.weight(.semibold))
                .foregroundStyle(.appAccent)
                .lineLimit(1)
                .fixedSize(horizontal: true, vertical: false)
                .padding(.horizontal, DesignTokens.Spacing.small)
                .padding(.vertical, DesignTokens.Spacing.tightPadding)
                .background(Color.appAccent.opacity(DesignTokens.Opacity.subtle))
                .clipShape(Capsule())
        }
        .buttonStyle(.plain)
    }

    // MARK: - 编辑精选横幅

    private var featuredPlugin: MarketPlugin? {
        guard selectedTab == 0, selectedCategory == nil, searchText.isEmpty else { return nil }
        return filteredMarketPlugins.first
    }

    private func featuredBanner(for plugin: MarketPlugin) -> some View {
        let bannerContent = HStack(spacing: DesignTokens.Spacing.standardPadding) {
            VStack(alignment: .leading, spacing: DesignTokens.Spacing.tiny) {
                Label(L10n.Plugin.marketTitle, systemImage: DesignTokens.Icons.sparkles)
                    .font(.caption2.weight(.semibold))
                    .foregroundStyle(.appAccent)
                    .padding(.horizontal, DesignTokens.Spacing.small)
                    .padding(.vertical, DesignTokens.Spacing.atomic)
                    .background(Color.appAccent.opacity(DesignTokens.Opacity.subtle))
                    .clipShape(Capsule())

                Text(plugin.name)
                    .font(.headline.weight(.bold))
                    .foregroundStyle(.appText)
                    .lineLimit(1)

                Text(plugin.description)
                    .font(.caption)
                    .foregroundStyle(.appSecondary)
                    .lineLimit(Self.featuredSummaryLineLimit)
                    .multilineTextAlignment(.leading)
            }

            Spacer(minLength: DesignTokens.Spacing.small)

            Image(systemName: DesignTokens.Icons.forward)
                .font(.caption.weight(.semibold))
                .foregroundStyle(.appAccent)
                .frame(width: DesignTokens.IconSize.large, height: DesignTokens.IconSize.large)
                .background(Color.appAccent.opacity(DesignTokens.Opacity.subtle))
                .clipShape(Circle())
        }
        .padding(DesignTokens.Spacing.standardPadding)
        .background(
            LinearGradient(
                colors: [
                    Color.appAccent.opacity(DesignTokens.Opacity.subtle),
                    Color.appCard.opacity(DesignTokens.Opacity.prominent)
                ],
                startPoint: .topLeading,
                endPoint: .bottomTrailing
            )
        )
        .clipShape(RoundedRectangle(cornerRadius: DesignTokens.SystemRadius.section, style: .continuous))
        .overlay(
            RoundedRectangle(cornerRadius: DesignTokens.SystemRadius.section, style: .continuous)
                .stroke(Color.appAccent.opacity(DesignTokens.Opacity.dim), lineWidth: DesignTokens.SystemStroke.hairline)
        )

        return Group {
            if isWideCanvas {
                Button {
                    presentedMarketPlugin = plugin
                } label: {
                    bannerContent
                }
                .buttonStyle(.plain)
            } else {
                NavigationLink(destination: PluginDetailView(plugin: plugin, marketService: marketService)) {
                    bannerContent
                }
            }
        }
        .padding(.horizontal, DesignTokens.Spacing.standardPadding)
    }

    // MARK: - 列表数据与网格

    private var filteredLocalPlugins: [any KnowledgePlugin] {
        registry.plugins.filter { plugin in
            matchesSearch(plugin.manifest.name, summary: plugin.manifest.description)
        }
    }

    private var filteredMarketPlugins: [MarketPlugin] {
        marketService.availablePlugins.filter { plugin in
            matchesSearch(plugin.name, summary: plugin.description) && matchesCategory(plugin.category)
        }
    }

    private var wideGridColumns: [GridItem] {
        [GridItem(.adaptive(minimum: DesignSystem.Vault.gridCardMin, maximum: DesignSystem.Vault.gridCardMax), spacing: DesignTokens.Spacing.standardPadding)]
    }

    /// 本地已启用/已安装的插件列表区域
    private var myPluginsSection: some View {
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
    private var marketSection: some View {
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

    private struct CategoryDescriptor {
        let title: String
        let icon: String
        let key: String?
    }

    private var categoryDescriptors: [CategoryDescriptor] {
        [
            CategoryDescriptor(title: L10n.Plugin.Category.all, icon: DesignTokens.Icons.storefront, key: nil),
            CategoryDescriptor(title: L10n.Plugin.Category.efficiency, icon: DesignTokens.Icons.boltFill, key: PluginConstants.Category.efficiency),
            CategoryDescriptor(title: L10n.Plugin.Category.reading, icon: DesignTokens.Icons.booksVerticalFill, key: PluginConstants.Category.reading),
            CategoryDescriptor(title: L10n.Plugin.Category.social, icon: DesignTokens.Icons.bubbleLeftAndRight, key: PluginConstants.Category.social),
            CategoryDescriptor(title: L10n.Plugin.Category.other, icon: DesignTokens.Icons.puzzlepieceExtensionFill, key: PluginConstants.Category.other)
        ]
    }

    private func categoryCount(for key: String?) -> Int {
        guard let key else { return marketService.availablePlugins.count }
        return marketService.availablePlugins.filter { plugin in
            if key == PluginConstants.Category.other {
                return plugin.category == nil || plugin.category == PluginConstants.Category.other
            }
            return plugin.category == key
        }.count
    }

    private var categoryPillsSection: some View {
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

    private func categoryPill(item: CategoryDescriptor, count: Int) -> some View {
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

    private func localIconName(for id: String) -> String {
        PluginIconResolver.localIconName(for: id)
    }

    private func determineSource(for pluginID: String) -> PluginSource {
        if marketService.availablePlugins.isEmpty && !marketService.isLoading {
            return .unknown
        }
        let isMarket = marketService.availablePlugins.contains { marketPlugin in
            pluginID == marketPlugin.id || pluginID.hasSuffix("." + marketPlugin.id)
        }
        return isMarket ? .community : .local
    }

    private func matchesSearch(_ name: String, summary: String) -> Bool {
        searchText.isEmpty
            || name.localizedCaseInsensitiveContains(searchText)
            || summary.localizedCaseInsensitiveContains(searchText)
    }

    private func matchesCategory(_ category: String?) -> Bool {
        guard let sel = selectedCategory else { return true }
        if sel == PluginConstants.Category.other {
            return category == nil || category == PluginConstants.Category.other
        }
        return category == sel
    }
}
