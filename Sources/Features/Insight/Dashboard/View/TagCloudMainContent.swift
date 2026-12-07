//
//  TagCloudMainContent.swift
//  ZhiYu
//
//  Created by Antigravity on 2026/05/23.
//  Copyright © 2026 WangChong. All rights reserved.
//
//  系统层级：[L3] 表现层
//  核心职责：标签管理主界面的布局组合 —— 搜索输入卡、悬浮控制舱工具栏、标签云展示区与
//  关联页面列表区的垂直堆叠编排。
//

import SwiftUI
import UFPDesignSystem

// MARK: - 主界面布局

extension TagCloudViewContent {

    /// 组合主界面布局
    var mainContent: some View {
        let isExp = appEnv.screenClass == .expansive

        return VStack(spacing: 0) {
            // 1. 搜索输入卡片
            if !coordinator.tags.isEmpty {
                searchInputCard
            }

            // 2. 悬浮毛玻璃控制舱 (Unified Toolbar Cabinet)
            if !isWideCanvas {
                unifiedToolbar(isExp: isExp)
            }

            // 3. 标签云展示区（带标准边框的卡片）
            if coordinator.tags.isEmpty {
                emptyTagsView
            } else {
                tagCloudSection
            }

            // 4. 关联页面列表区（宽画布双栏模式下已由右栏承载，不再在左栏重复展示）
            if !isWideCanvas {
                relatedPagesSection
            }

            // 添加弹性间距，确保内容不满一屏时背景色依然能覆盖全屏
            Spacer(minLength: 0)
        }
    }

    // MARK: - 搜索输入卡

    private var searchInputCard: some View {
        InsightSearchBar(
            placeholder: L10n.Search.filterTags,
            text: $coordinator.searchText,
            horizontalPadding: isWideCanvas ? DesignTokens.Spacing.standardPadding : DesignTokens.Spacing.huge,
            bottomPadding: DesignTokens.Spacing.tiny
        )
        .padding(.top, DesignTokens.Spacing.medium)
    }

    // MARK: - 悬浮控制舱

    private func unifiedToolbar(isExp: Bool) -> some View {
        HStack(spacing: DesignTokens.SystemSpacing.element) {
            Spacer()

            if !coordinator.isEditMode {
                // ➕ 新建按钮：主操作使用强调色填充 + 白色文字，深浅色模式下均清晰高对比
                toolbarCapsuleButton(
                    icon: DesignTokens.Icons.plus,
                    title: L10n.Tag.Management.addNew,
                    foregroundColor: Color.theme.white,
                    backgroundColor: Color.appAccent,
                    borderColor: Color.appAccent,
                    action: { coordinator.showAddTagDialog = true }
                )
            }

            // ✏️ 管理/编辑按钮：次操作使用语义化 .appText + 卡片背景，适配浅色/深色主题
            toolbarCapsuleButton(
                icon: coordinator.isEditMode ? DesignTokens.Icons.check : DesignTokens.Icons.listBulletIndent,
                title: coordinator.isEditMode ? L10n.Common.ok : L10n.Tag.Management.manageTitle,
                foregroundColor: coordinator.isEditMode ? Color.theme.green : .appText,
                backgroundColor: coordinator.isEditMode
                    ? Color.theme.green.opacity(DesignTokens.Opacity.glass)
                    : Color.appCard.opacity(DesignTokens.Opacity.prominent),
                borderColor: coordinator.isEditMode
                    ? Color.theme.green.opacity(DesignTokens.Opacity.soft)
                    : Color.appBorder.opacity(DesignTokens.Opacity.soft),
                action: {
                    coordinator.isEditMode.toggle()
                    if !coordinator.isEditMode { coordinator.selectedTagsForBulk.removeAll() }
                }
            )
        }
        .padding(.horizontal, isExp ? DesignTokens.Spacing.wide : DesignTokens.Spacing.medium)
        .padding(.top, DesignTokens.Spacing.medium)
        .padding(.bottom, DesignTokens.SystemSpacing.element)
    }

    /// 工具栏胶囊按钮：图标 + 文本 + 统一语义化胶囊样式
    @ViewBuilder
    private func toolbarCapsuleButton(
        icon: String,
        title: String,
        foregroundColor: Color,
        backgroundColor: Color,
        borderColor: Color,
        action: @escaping () -> Void
    ) -> some View {
        Button(action: action) {
            HStack(spacing: DesignTokens.SystemSpacing.small) {
                Image(systemName: icon)
                    .font(.system(size: actionBtnIconFontSize, weight: .bold))
                Text(title)
                    .font(.system(size: viewModeFontSize - 1, weight: .semibold))
                    .lineLimit(1)
            }
            .fixedSize(horizontal: true, vertical: false)
            .foregroundStyle(foregroundColor)
            .padding(.horizontal, DesignTokens.SystemSpacing.medium)
            .frame(height: actionBtnDiameter)
            .background(backgroundColor)
            .clipShape(Capsule())
            .overlay(Capsule().stroke(borderColor, lineWidth: DesignTokens.SystemStroke.divider))
            .contentShape(Capsule())
        }
        .buttonStyle(.plain)
    }

    // MARK: - 标签云展示区

    private var tagCloudSection: some View {
        VStack(alignment: .leading, spacing: DesignTokens.Spacing.medium) {
            VStack(alignment: .leading, spacing: DesignTokens.Spacing.small) {
                HStack(spacing: DesignTokens.Spacing.small) {
                    AppSectionHeader(
                        title: L10n.Tag.allTags,
                        icon: DesignTokens.Icons.tag,
                        iconColor: .appAccent
                    )
                    Spacer()
                    Text(L10n.Tag.tagCount(coordinator.filteredTags.count))
                        .font(.caption2)
                        .foregroundStyle(.appSecondary)
                        .lineLimit(1)
                }
                if isWideCanvas {
                    wideHeaderActionButtons
                }
            }
            .padding(.horizontal, DesignTokens.Spacing.tiny)

            VStack(spacing: 0) {
                tagScrollView
            }
            .appContainer(background: Color.appCard.opacity(DesignTokens.Colors.Opacity.glassOpacity), padding: false)
            .overlay(alignment: .bottom) {
                if coordinator.isEditMode && !coordinator.selectedTagsForBulk.isEmpty {
                    bulkActionBar
                }
            }
        }
        .padding(.horizontal, isWideCanvas ? DesignTokens.Spacing.standardPadding : DesignTokens.Spacing.huge)
        .padding(.top, isWideCanvas ? DesignTokens.Spacing.medium : 0)
        .padding(.bottom, isWideCanvas ? DesignTokens.Spacing.standardPadding : DesignSystem.Layout.columnSpacing)
    }

    /// 宽画布左栏紧凑头部操作组：与“全部标签”同行右对齐，消除单独一行悬空留白
    private var wideHeaderActionButtons: some View {
        HStack(spacing: DesignTokens.Spacing.small) {
            if !coordinator.isEditMode {
                toolbarCapsuleButton(
                    icon: DesignTokens.Icons.plus,
                    title: L10n.Tag.Management.addNew,
                    foregroundColor: Color.theme.white,
                    backgroundColor: Color.appAccent,
                    borderColor: Color.appAccent,
                    action: { coordinator.showAddTagDialog = true }
                )
            }
            toolbarCapsuleButton(
                icon: coordinator.isEditMode ? DesignTokens.Icons.check : DesignTokens.Icons.listBulletIndent,
                title: coordinator.isEditMode ? L10n.Common.ok : L10n.Tag.Management.manageTitle,
                foregroundColor: coordinator.isEditMode ? Color.theme.green : .appText,
                backgroundColor: coordinator.isEditMode
                    ? Color.theme.green.opacity(DesignTokens.Opacity.glass)
                    : Color.appCard.opacity(DesignTokens.Opacity.prominent),
                borderColor: coordinator.isEditMode
                    ? Color.theme.green.opacity(DesignTokens.Opacity.soft)
                    : Color.appBorder.opacity(DesignTokens.Opacity.soft),
                action: {
                    coordinator.isEditMode.toggle()
                    if !coordinator.isEditMode { coordinator.selectedTagsForBulk.removeAll() }
                }
            )
        }
    }

    // MARK: - 关联页面列表区

    private var relatedPagesSection: some View {
        VStack(alignment: .leading, spacing: DesignTokens.Spacing.medium) {
            HStack {
                AppSectionHeader(
                    title: L10n.Tag.relatedPagesTitle,
                    icon: DesignTokens.Icons.docOnDocFill,
                    iconColor: .appSource
                )
                Spacer()
                if coordinator.selectedTag != nil, !coordinator.isEditMode {
                    Text(L10n.Tag.Action.tagPages(coordinator.filteredPages.count))
                        .font(.caption2)
                        .foregroundStyle(.appSecondary)
                }
            }
            .padding(.horizontal, DesignTokens.Spacing.tiny)

            pagesListView
                .appContainer(background: Color.appCard.opacity(DesignTokens.Colors.Opacity.glassOpacity), padding: false)
                .frame(minHeight: DesignTokens.Metrics.sourceCardHeight)
        }
        .padding(.horizontal, DesignTokens.Spacing.huge)
        .padding(.bottom, DesignSystem.Layout.columnSpacing)
    }
}
