//
//  SearchView+Components.swift
//  ZhiYu
//
//  Created by Antigravity on 2026/12/04.
//  Copyright © 2026 WangChong. All rights reserved.
//
//  系统层级：[L3] 表现层
//  核心职责：提供 SearchView 诊断指标卡片、筛选条组件与 FilterPill。
//

import SwiftUI
import UFPCore
import UFPDesignSystem

extension SearchView {
    func diagnosticMetricCard(title: String, value: String, color: Color) -> some View {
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

    func runAdvancedSearch() {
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

    var filterStatusLabelColor: Color {
        filterStatus == nil ? .appSecondary : .appAccent
    }

    var filterStatusBackgroundColor: Color {
        filterStatus == nil ? Color.appCard.opacity(DesignTokens.SystemOpacity.active) : Color.appAccent.opacity(DesignTokens.SystemOpacity.faint)
    }

    /// 筛选区竖向分隔线，消除 2 处重复的 Divider().frame().background() 链
    @ViewBuilder
    func filterDivider() -> some View {
        Divider().frame(height: DesignTokens.IconSize.standard).background(Color.appBorder)
    }

    /// 筛选 Menu 的胶囊标签，消除 Status/Sort 两处重复的 HStack+padding+background+Capsule 链
    @ViewBuilder
    func filterMenuLabel(icon: String, title: String, background: Color, foreground: Color) -> some View {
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
