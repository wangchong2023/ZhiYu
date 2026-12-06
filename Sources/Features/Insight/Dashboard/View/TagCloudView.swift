//
//  TagCloudView.swift
//  ZhiYu
//
//  Created by Antigravity on 2026/05/23.
//  Copyright © 2026 WangChong. All rights reserved.
//
//  系统层级：[L3] 表现层
//  核心职责：标签管理的顶层视图容器与核心内容视图的声明，负责状态持有、生命周期任务调度与
//  弹窗逻辑挂载。主内容布局、子视图组件、对话框及渲染微组件已拆分至独立文件。
//

import SwiftUI
import UFPCore
import Dependencies
import UFPDesignSystem

// MARK: - 标签云视图 (导航容器)

/// 标签管理的顶层视图容器，负责承载主内容
struct TagCloudView: View {
    /// 初始选中的标签（由外部跳转传入）
    var initialTag: String?

    var body: some View {
        TagCloudViewContent(initialTag: initialTag)
    }
}

// MARK: - 标签管理主内容

/// 标签管理的核心业务逻辑与界面实现
struct TagCloudViewContent: View {
    // ── 外部依赖 ──
    @Environment(AppStore.self) var store
    @Environment(Router.self) var router
    @Environment(\.isWideCanvas) var isWideCanvas
    @Dependency(\.appEnvironment) var appEnv: any AppEnvironmentProtocol

    // 使用协调器管理状态与交互
    let initialTag: String?
    @State var coordinator: TagCloudCoordinator
    @State var showBulkDeleteConfirm = false
    @State var displayMode: DisplayMode = .list
    @State private var showSearchBar = false
    @State var isExpanded = false

    enum DisplayMode {
        case list
    }

    // ── 顶部工具栏重构排版与透明度设计常量 (杜绝魔鬼数字与 swiftlint 禁用) ──
    let actionBtnDiameter: CGFloat = 36.0
    let toolbarCornerRadius: CGFloat = 22.0
    let bubbleCanvasMinHeight: CGFloat = 280.0
    let viewModeFontSize: CGFloat = 13.0
    let actionBtnIconFontSize: CGFloat = 14.0
    let actionBtnBgOpacity = 0.6
    let actionBtnBorderOpacity = 0.3
    let toolbarBgOpacity = 0.45
    let toolbarBorderOpacity = 0.35

    // ── 列表折叠遮罩设计常量 ──
    let listCollapseGradientHeight: CGFloat = 35.0
    let listCollapseGradientOpacity = 0.8

    /// 初始化路由状态
    /// - Parameter initialTag: 外部传入的初始选中标签
    init(initialTag: String? = nil) {
        self.initialTag = initialTag
        self._coordinator = State(initialValue: TagCloudCoordinator(initialTag: initialTag))
    }

    var body: some View {
        @Bindable var coordinator = coordinator

        Group {
            if isWideCanvas {
                AdaptiveSplitPane(
                    persistenceKey: FeatureConstants.WorkspaceV2.SplitPersistenceKey.tagCloud,
                    minLeadingWidth: FeatureConstants.WorkspaceV2.splitMinWidth,
                    defaultLeadingWidth: FeatureConstants.WorkspaceV2.splitDefaultWidth,
                    maxLeadingWidth: FeatureConstants.WorkspaceV2.splitMaxWidth
                ) {
                    mainContent
                        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
                } trailing: {
                    wideTaggedPagesPane
                }
            } else {
                mainContent
                    .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
            }
        }
        .background(PageBackgroundView(accentColor: Color.theme.blue))
        .appSubPageToolbar(title: L10n.Tag.title)
        .task {
            await coordinator.fetchData()
            if isWideCanvas && coordinator.selectedTag == nil {
                coordinator.selectedTag = coordinator.tags.first?.tag
            }
        }
        .onChange(of: initialTag) { _, newTag in
            coordinator.selectedTag = newTag
        }
        .onChange(of: store.pages) { _, _ in
            Task { await coordinator.fetchData() }
        }
        // 关键优化：将繁重的弹窗及确认对话框逻辑移至独立子视图，规避 SwiftUI 闭包过深导致的 Swift 编译器类型推演超时 (Type-Checking Timeout)
        .background {
            dialogsView
        }
    }

    @ViewBuilder
    private var wideTaggedPagesPane: some View {
        let activeTag = coordinator.selectedTag ?? coordinator.tags.first?.tag
        let matchedPages = activeTag.map { tag in
            store.pages.filter { $0.tags.contains(tag) }.sorted { $0.updatedAt > $1.updatedAt }
        } ?? []

        if let activeTag {
            let columns = Array(
                repeating: GridItem(.flexible(), spacing: DesignTokens.Spacing.medium),
                count: FeatureConstants.WorkspaceV2.tagPagesGridColumns
            )
            ScrollView {
                VStack(alignment: .leading, spacing: DesignTokens.Spacing.standardPadding) {
                    wideTagHeaderBar(tag: activeTag, count: matchedPages.count)

                    if matchedPages.isEmpty {
                        AppEmptyState.simple(
                            icon: DesignTokens.Icons.tagFill,
                            title: L10n.Search.noResults,
                            description: L10n.Search.noResultsHint
                        )
                        .frame(maxWidth: .infinity)
                        .padding(.vertical, DesignTokens.Spacing.giant)
                    } else {
                        LazyVGrid(columns: columns, spacing: DesignTokens.Spacing.medium) {
                            ForEach(matchedPages) { page in
                                Button {
                                    router.navigateToPage(id: page.id)
                                } label: {
                                    wideTaggedPageCard(page: page, highlightedTag: activeTag)
                                }
                                .buttonStyle(.plain)
                            }
                        }
                    }
                }
                .padding(DesignTokens.Spacing.standardPadding)
            }
        } else {
            AppEmptyState.simple(
                icon: DesignTokens.Icons.tagFill,
                title: L10n.Common.Workspace.selectPageHint,
                description: L10n.Search.noResultsHint
            )
            .frame(maxWidth: .infinity, maxHeight: .infinity)
        }
    }

    private func wideTagHeaderBar(tag: String, count: Int) -> some View {
        HStack(spacing: DesignTokens.Spacing.medium) {
            ZStack {
                Circle()
                    .fill(Color.appAccent.opacity(DesignTokens.Opacity.glass))
                    .frame(width: DesignTokens.IconSize.large, height: DesignTokens.IconSize.large)
                Image(systemName: DesignTokens.Icons.tagFill)
                    .font(.subheadline.weight(.semibold))
                    .foregroundStyle(Color.appAccent)
            }

            Text(tag)
                .font(.title3.weight(.bold))
                .foregroundStyle(.appText)
                .lineLimit(1)

            Spacer()

            Text(L10n.Search.pagesCount(count))
                .font(.caption.weight(.semibold).monospacedDigit())
                .foregroundStyle(Color.appAccent)
                .padding(.horizontal, DesignTokens.Spacing.medium)
                .padding(.vertical, DesignTokens.Spacing.tiny)
                .background(Color.appAccent.opacity(DesignTokens.Opacity.subtle))
                .clipShape(Capsule())
        }
        .padding(DesignTokens.Spacing.standardPadding)
        .appContainer(
            background: Color.appCard.opacity(DesignTokens.Opacity.prominent),
            cornerRadius: DesignTokens.Metrics.dashboardRadius,
            padding: false
        )
    }

    private func wideTaggedPageCard(page: KnowledgePage, highlightedTag: String) -> some View {
        let typeColor = Color.fromModelColorName(page.pageType.colorName)
        let previewText = page.content
            .replacingOccurrences(of: "\n", with: " ")
            .trimmingCharacters(in: .whitespacesAndNewlines)

        return VStack(alignment: .leading, spacing: DesignTokens.Spacing.small) {
            HStack(spacing: DesignTokens.Spacing.small) {
                Image(systemName: page.pageType.icon)
                    .font(.caption.weight(.semibold))
                    .foregroundStyle(typeColor)
                    .frame(width: DesignTokens.IconSize.medium, height: DesignTokens.IconSize.medium)
                    .background(typeColor.opacity(DesignTokens.Opacity.subtle))
                    .clipShape(RoundedRectangle(cornerRadius: DesignTokens.Spacing.smallRadius, style: .continuous))

                Text(page.pageType.displayName)
                    .font(.caption2.weight(.semibold))
                    .foregroundStyle(typeColor)
                    .padding(.horizontal, DesignTokens.Spacing.small)
                    .padding(.vertical, DesignTokens.Spacing.atomic)
                    .background(typeColor.opacity(DesignTokens.Opacity.subtle))
                    .clipShape(Capsule())

                Spacer()

                Text(page.updatedAt.formatted(Date.FormatStyle(date: .numeric, time: .omitted, locale: Localized.currentLocale)))
                    .font(.caption2.monospacedDigit())
                    .foregroundStyle(.appSecondary)
            }

            Text(page.title)
                .font(.headline)
                .foregroundStyle(.appText)
                .lineLimit(1)

            Text(previewText.isEmpty ? L10n.Vault.defaultDescription : previewText)
                .font(.footnote)
                .foregroundStyle(.appSecondary)
                .lineLimit(FeatureConstants.WorkspaceV2.tagCardSummaryLineLimit)
                .multilineTextAlignment(.leading)

            Spacer(minLength: DesignTokens.Spacing.tiny)

            widePageTagChips(tags: page.tags, highlightedTag: highlightedTag)
        }
        .padding(DesignTokens.Spacing.standardPadding)
        .frame(maxWidth: .infinity, minHeight: DesignTokens.Metrics.sourceCardHeight, alignment: .topLeading)
        .appContainer(
            background: Color.appCard.opacity(DesignTokens.Opacity.dim),
            cornerRadius: DesignTokens.Spacing.cardRadius,
            padding: false
        )
        .contentShape(RoundedRectangle(cornerRadius: DesignTokens.Spacing.cardRadius, style: .continuous))
    }

    private func widePageTagChips(tags: [String], highlightedTag: String) -> some View {
        HStack(spacing: DesignTokens.Spacing.tiny) {
            ForEach(tags.prefix(FeatureConstants.WorkspaceV2.tagCardPreviewTagsLimit), id: \.self) { tag in
                let isHighlighted = tag == highlightedTag
                Text(tag)
                    .font(.caption2.weight(isHighlighted ? .semibold : .regular))
                    .foregroundStyle(isHighlighted ? Color.appAccent : .appSecondary)
                    .lineLimit(1)
                    .padding(.horizontal, DesignTokens.Spacing.small)
                    .padding(.vertical, DesignTokens.Spacing.atomic)
                    .background(
                        isHighlighted
                            ? Color.appAccent.opacity(DesignTokens.Opacity.subtle)
                            : Color.appBackground.opacity(DesignTokens.Opacity.medium)
                    )
                    .clipShape(Capsule())
            }
            Spacer(minLength: 0)
        }
    }
}
