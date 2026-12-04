//
//  PageDetailView+Links.swift
//  ZhiYu
//
//  Created by Antigravity on 2026/12/04.
//  Copyright © 2026 WangChong. All rights reserved.
//
//  系统层级：[L3] 表现层
//  核心职责：提供 PageDetailView 潜在双链建议行及扫描状态背景修饰符。
//

import SwiftUI
import UFPCore
import Dependencies
import UFPDesignSystem

extension PageDetailView {
    /// 渲染单条潜在双链建议行及一键应用按钮
    @ViewBuilder
    func potentialLinkRow(link: PotentialLinkSuggestion, store: AppStore, aiStore: AIWorkflowStore) -> some View {
        HStack {
            VStack(alignment: .leading, spacing: DesignTokens.Spacing.atomic) {
                HStack(spacing: DesignTokens.Spacing.tiny) {
                    Text(link.sourceTitle)
                        .font(.subheadline.bold())
                        .foregroundStyle(.appText)
                    Image(systemName: DesignTokens.Icons.forward)
                        .font(.caption2)
                        .foregroundStyle(.appSecondary)
                    Text("[[\(link.targetTitle)]]")
                        .font(.subheadline.bold())
                        .foregroundStyle(.appAccent)
                }
            }

            Spacer()

            Button(action: {
                Task {
                    await store.applyPotentialLink(link)
                    aiStore.removePotentialLink(id: link.id)
                    toastManager.show(type: .success, message: L10n.Lint.apply)
                }
            }) {
                Text(L10n.Lint.apply)
                    .font(.caption.bold())
                    .foregroundStyle(.white)
                    .padding(.horizontal, DesignTokens.Spacing.medium)
                    .padding(.vertical, DesignTokens.Spacing.tiny)
                    .background(Color.appAccent)
                    .clipShape(Capsule())
            }
            .buttonStyle(ScaleButtonStyle())
        }
        .borderedCardStyle(
            horizontalPadding: DesignTokens.Spacing.medium,
            verticalPadding: DesignTokens.Spacing.medium,
            backgroundOpacity: DesignTokens.Opacity.solid,
            cornerRadius: DesignTokens.Spacing.tightPadding,
            borderWidth: DesignTokens.SystemStroke.divider,
            borderColor: .appBorder,
            borderOpacity: DesignTokens.Colors.Opacity.glassOpacity
        )
    }
}

// MARK: - 扫描状态背景修饰符
extension View {
    /// 扫描状态卡片背景：padding + frame(maxWidth) + background(RoundedRectangle.fill)
    func scanStatusBackground(backgroundOpacity: Double, useAccent: Bool) -> some View {
        self
            .padding()
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(
                RoundedRectangle(cornerRadius: DesignTokens.Spacing.largeRadius)
                    .fill(useAccent ? Color.appAccent.opacity(backgroundOpacity) : Color.appCard.opacity(backgroundOpacity))
            )
    }
}
