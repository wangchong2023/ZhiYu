//
//  KnowledgePageListView+Components.swift
//  ZhiYu
//
//  Created by Antigravity on 2026/12/04.
//  Copyright © 2026 WangChong. All rights reserved.
//
//  系统层级：[L3] 表现层
//  核心职责：提供 KnowledgePageListContent 宽画布详情栏及列表统计/按压按钮通用子视图。
//

import SwiftUI
import UFPDesignSystem

extension KnowledgePageListContent {
    @ViewBuilder
    var wideDetailCanvas: some View {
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
