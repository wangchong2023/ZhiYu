//
//  TagCloudSubViews.swift
//  ZhiYu
//
//  Created by Antigravity on 2026/05/23.
//  Copyright © 2026 WangChong. All rights reserved.
//
//  系统层级：[L3] 表现层
//  核心职责：标签管理界面的子视图组件 —— 批量操作底栏、空状态占位、标签滚动列表（列表/气泡双模式）
//  与关联页面列表渲染。
//

import SwiftUI
import UFPDesignSystem

// 标签云业务阈值常量
private enum InsightBusinessConstants {
    /// 列表模式下标签折叠触发阈值
    static let tagCollapseThreshold = 12
}

// MARK: - 子视图组件

extension TagCloudViewContent {

    var bulkActionBar: some View {
        HStack {
            Text(L10n.Tag.Management.selectedCount(coordinator.selectedTagsForBulk.count))
                .font(.subheadline.bold())
                .foregroundStyle(.white)
            Spacer()
            Button(role: .destructive, action: { showBulkDeleteConfirm = true }) {
                Text(L10n.Common.Misc.bulkDelete)
                    .padding(.horizontal, DesignTokens.Spacing.large)
                    .padding(.vertical, DesignTokens.SystemSpacing.small) // 6
                    .background(Color.theme.red)
                    .clipShape(Capsule())
                    .foregroundStyle(.white)
            }
            .buttonStyle(.plain)
        }
        .padding()
        .background(BlurView().background(Color.appAccent.opacity(DesignTokens.Colors.Opacity.surfaceOpacity)))
        .clipShape(RoundedRectangle(cornerRadius: DesignTokens.Spacing.cardRadius))
        .padding()
        .transition(.move(edge: .bottom).combined(with: .opacity))
    }

    var emptyTagsView: some View {
        AppEmptyState(
            icon: DesignTokens.Icons.tag,
            title: L10n.Tag.Action.noTags,
            hint: L10n.Tag.Action.noTagsHint
        )
        .frame(maxHeight: .infinity)
    }

    func bubbleRatio(for count: Int) -> Double {
        TagBubbleCloudCanvas.normalizedBubbleRatio(for: count, counts: coordinator.filteredTags.map { $0.count }, zeroDiffFallback: 0.5)
    }

    var tagScrollView: some View {
        let isListMode = displayMode == .list
        let tags = coordinator.filteredTags
        let shouldCollapse = !isWideCanvas && isListMode && tags.count > InsightBusinessConstants.tagCollapseThreshold && !isExpanded
        let displayedTags = shouldCollapse ? Array(tags.prefix(InsightBusinessConstants.tagCollapseThreshold)) : tags

        return VStack(spacing: 0) {
            if isListMode {
                ScrollView {
                    FlowLayout(spacing: DesignSystem.Grid.flowSpacing) {
                        ForEach(displayedTags, id: \.tag) { tagItem in
                            TagCapsuleView(
                                item: tagItem,
                                coordinator: coordinator,
                                bubbleRatio: bubbleRatio(for: tagItem.count),
                                isBubbleMode: false
                            )
                        }
                    }
                    .padding(DesignTokens.Spacing.medium)
                }
                .frame(maxHeight: (isWideCanvas || isExpanded) ? .infinity : DesignTokens.Metrics.maxTagCloudHeight)
                .fixedSize(horizontal: false, vertical: !isWideCanvas)
                .overlay(alignment: .bottom) {
                    if shouldCollapse {
                        LinearGradient(
                            colors: [.clear, Color.appCard.opacity(listCollapseGradientOpacity), Color.appCard],
                            startPoint: .top,
                            endPoint: .bottom
                        )
                        .frame(height: listCollapseGradientHeight)
                        .allowsHitTesting(false)
                    }
                }
            } else {
                // 气泡云模式：直接挂载新实现的双向鱼眼蜂窝画布，并撑满布局容器
                TagBubbleCloudCanvas(coordinator: coordinator)
                    .frame(minHeight: bubbleCanvasMinHeight, maxHeight: .infinity)
            }

            if !isWideCanvas && isListMode && tags.count > InsightBusinessConstants.tagCollapseThreshold {
                expandCollapseButton
            }
        }
    }

    private var expandCollapseButton: some View {
        HStack {
            Spacer()
            if !isExpanded {
                Button(action: {
                    withAnimation(.spring()) {
                        isExpanded = true
                    }
                }) {
                    HStack(spacing: DesignTokens.Spacing.tiny) {
                        Text(L10n.Tag.expandAll)
                        Image(systemName: DesignTokens.Icons.chevronDown)
                    }
                    .font(.caption.bold())
                    .foregroundStyle(.appAccent)
                    .tagToggleCapsule(borderColor: .appAccent, borderOpacity: DesignTokens.Opacity.light)
                }
                .buttonStyle(.plain)
                .padding(.bottom, DesignTokens.Spacing.small)
            } else {
                Button(action: {
                    withAnimation(.spring()) {
                        isExpanded = false
                    }
                }) {
                    HStack(spacing: DesignTokens.Spacing.tiny) {
                        Text(L10n.Tag.collapse)
                        Image(systemName: DesignTokens.Icons.chevronUp)
                    }
                    .font(.caption.bold())
                    .foregroundStyle(.appSecondary)
                    .tagToggleCapsule(borderColor: .appBorder, borderOpacity: DesignTokens.Opacity.light)
                }
                .buttonStyle(.plain)
                .padding(.bottom, DesignTokens.Spacing.small)
            }
            Spacer()
        }
    }

    var pagesListView: some View {
        Group {
            if coordinator.selectedTag != nil, !coordinator.isEditMode {
                List {
                    Section {
                        ForEach(coordinator.filteredPages) { page in
                            Button {
                                Router.shared.path.append(AppRoute.pageDetail(id: page.id))
                            } label: {
                                PageRowView(page: page, compact: true)
                                    .padding(.vertical, DesignTokens.Spacing.tiny)
                            }
                            .listRowBackground(
                                RoundedRectangle(cornerRadius: DesignTokens.Spacing.cardRadius)
                                    .fill(Color.appCard.opacity(DesignTokens.Colors.Opacity.softOpacity))
                                    .commonContentPadding(horizontal: DesignTokens.Spacing.small, vertical: DesignTokens.Spacing.tiny)
                            )
                            .skipOnWatch { $0.listRowSeparator(.hidden) }
                        }
                    }
                }
                .listStyle(.plain)
                .scrollContentBackground(.hidden)
                .frame(maxHeight: .infinity)
            } else {
                VStack(spacing: DesignTokens.Spacing.medium) {
                    Image(systemName: coordinator.isEditMode ? DesignTokens.Icons.checklist : DesignTokens.Icons.tag)
                        .font(.system(size: DesignTokens.Spacing.iconHuge))
                        .foregroundStyle(.appSecondary.opacity(DesignTokens.Colors.Opacity.translucentOpacity))
                    Text(coordinator.isEditMode ? L10n.Tag.Management.selectToManage : L10n.Tag.Cloud.selectTag)
                        .font(.subheadline)
                        .foregroundStyle(.appSecondary)
                }
                .frame(maxWidth: .infinity)
                .frame(height: DesignTokens.Metrics.sourceCardHeight)
                .background(Color.appBackground.opacity(DesignTokens.Colors.Opacity.ghostOpacity))
                .onTapGesture {
                    if coordinator.isEditMode { coordinator.isEditMode = false }
                }
            }
        }
    }
}

// MARK: - 标签切换胶囊修饰符
private extension View {
    /// 标签切换胶囊：padding + background + clipShape(Capsule) + overlay(stroke)
    func tagToggleCapsule(borderColor: Color, borderOpacity: Double) -> some View {
        self
            .padding(.horizontal, DesignTokens.Spacing.large)
            .padding(.vertical, DesignTokens.Spacing.small)
            .background(Color.appCard)
            .clipShape(Capsule())
            .overlay(
                Capsule().stroke(borderColor.opacity(borderOpacity), lineWidth: DesignTokens.SystemStroke.divider)
            )
    }
}
