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
struct IdentifiedPluginManifest: Identifiable, Hashable {
    var id: String { manifest.id }
    let manifest: PluginManifest
}

/// 插件中心视图（支持插件市场与本地已安装插件管理）
struct PluginCenterView: View {
    @Environment(\.dismiss) private var dismiss
    @Environment(\.interfaceIdiom) private var idiom
    @Environment(\.isWideCanvas) var isWideCanvas
    @Environment(Router.self) var router
    @Dependency(\.pluginRegistry) var registry
    @StateObject var marketService: PluginMarketService

    @State var selectedTab = 0
    @State var searchText = ""
    @State private var isSafeModeOn = true
    @State private var showSafeModeWarning = false
    @State private var showFileImporter = false
    @State var selectedCategory: String?
    @State var presentedMarketPlugin: MarketPlugin?
    @State var presentedLocalManifest: IdentifiedPluginManifest?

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
        .modifier(PluginDetailPresentationModifier(
            idiom: idiom,
            presentedMarketPlugin: $presentedMarketPlugin,
            presentedLocalManifest: $presentedLocalManifest,
            marketService: marketService
        ))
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
        let bannerContent = featuredBannerCard(for: plugin)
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

    private func featuredBannerCard(for plugin: MarketPlugin) -> some View {
        HStack(spacing: DesignTokens.Spacing.standardPadding) {
            VStack(alignment: .leading, spacing: DesignTokens.Spacing.tiny) {
                Text(L10n.Plugin.marketTitle)
                    .font(.caption2.weight(.semibold))
                    .foregroundStyle(.appSecondary)
                    .padding(.horizontal, DesignTokens.Spacing.small)
                    .padding(.vertical, DesignTokens.Spacing.atomic)
                    .background(Color.appCard)
                    .clipShape(Capsule())
                    .overlay(
                        Capsule()
                            .strokeBorder(Color.appBorder.opacity(DesignTokens.Opacity.dim), lineWidth: DesignTokens.SystemStroke.hairline)
                    )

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
    }
}

/// 插件详情呈现策略：macOS 窗口保留单层 Sheet，iOS/iPadOS 在宿主导航栈内推入详情页，避免 Cover 内叠 Sheet
private struct PluginDetailPresentationModifier: ViewModifier {
    let idiom: InterfaceIdiom
    @Binding var presentedMarketPlugin: MarketPlugin?
    @Binding var presentedLocalManifest: IdentifiedPluginManifest?
    let marketService: PluginMarketService

    /// 按平台分派详情呈现：macOS 用自适应 Sheet（窗口内单层），
    /// iOS/iPadOS 推入宿主导航栈（navigationDestination），避免 Cover 内叠 Sheet 的操作层级问题
    @ViewBuilder
    func body(content: Content) -> some View {
        if idiom == .mac {
            content
                .appAdaptiveSheet(item: $presentedMarketPlugin, preset: .standard) { plugin in
                    AppSheetContainer(
                        title: plugin.name,
                        mode: .inspector(dismissTitle: L10n.Common.close, onDismiss: {
                            presentedMarketPlugin = nil
                        })
                    ) {
                        PluginDetailView(plugin: plugin, marketService: marketService, usesEmbeddedBackground: true)
                    }
                }
                .appAdaptiveSheet(item: $presentedLocalManifest, preset: .standard) { item in
                    AppSheetContainer(
                        title: item.manifest.name,
                        mode: .inspector(dismissTitle: L10n.Common.close, onDismiss: {
                            presentedLocalManifest = nil
                        })
                    ) {
                        LocalPluginDetailView(manifest: item.manifest, usesEmbeddedBackground: true)
                    }
                }
        } else {
            content
                .navigationDestination(item: $presentedMarketPlugin) { plugin in
                    PluginDetailView(plugin: plugin, marketService: marketService, usesEmbeddedBackground: true)
                        .navigationTitle(plugin.name)
                        .appNavigationBarTitleDisplayMode(.inline)
                }
                .navigationDestination(item: $presentedLocalManifest) { item in
                    LocalPluginDetailView(manifest: item.manifest, usesEmbeddedBackground: true)
                        .navigationTitle(item.manifest.name)
                        .appNavigationBarTitleDisplayMode(.inline)
                }
        }
    }
}
