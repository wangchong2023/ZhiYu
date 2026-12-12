//
//  NotebookCard.swift
//  ZhiYu
//
//  Created by Antigravity on 2026/05/23.
//  Copyright © 2026 WangChong. All rights reserved.
//
//  系统层级：[L3] 表现层
//  核心职责：笔记本中心：入口页面、笔记本卡片、创建表单。
//
import SwiftUI
import UFPDesignSystem

/// 笔记本网格卡片组件。
/// 
/// 该组件承载于 [L2] 业务功能层笔记本工作台。它直观展示笔记本卡片元数据（包含图标、名、更新时间及相对描述），
/// 并且深度挂载了由 Task 2 升级的 `AppCardButtonStyle`，使用户在点击、长按或执行 ContextMenu 时获得拟真阻尼按压物理回跃触感。
struct NotebookCard: View {
    
    /// 获取当前笔记本工作台的数据和路由视图模型
    @Environment(NotebookHubViewModel.self) var viewModel
    @Environment(\.isWideCanvas) private var isWideCanvas
    @Environment(\.interfaceIdiom) private var idiom
    @State private var isHoveringEdit = false
    @State private var isHoveringDelete = false
    
    /// 当前卡片所绑定的笔记本元数据实体 (Vault)
    let notebook: Vault
    
    /// 当用户点击该笔记本卡片时触发的回调行为
    let action: () -> Void
    
    /// 笔记本卡片的渲染视图布局
    var body: some View {
        Button(action: action) {
            VStack(alignment: .leading, spacing: isWideCanvas ? DesignTokens.Spacing.standardPadding : DesignTokens.Spacing.medium) {
                // 1. 图标展示 (根据卡片哈希色计算出来的彩色发光底座，赋予视觉独特性)
                NotebookIconView(
                    emoji: notebook.defaultEmojiIcon,
                    backgroundShape: RoundedRectangle(cornerRadius: DesignTokens.Spacing.cardRadius, style: .continuous),
                    backgroundColor: colorForVault.opacity(DesignTokens.Opacity.subtle)
                )
                .padding(.top, DesignTokens.Spacing.tiny)
                
                // 2. 笔记本名称标题
                Text(notebook.name)
                    .font(.title3.weight(.bold))
                    .foregroundStyle(.primary)
                    .lineLimit(1)
                
                // 3. 摘要描述文案，字数过多时优雅截断
                Text(notebook.description ?? L10n.Vault.defaultDescription)
                    .font(.footnote)
                    .foregroundStyle(.secondary)
                    .lineLimit(2)
                    .multilineTextAlignment(.leading)
                
                Spacer(minLength: DesignTokens.Spacing.small)
                
                // 4. 元数据底部说明（宽屏单行；移动端上下两行，防止窄卡片挤压截断编辑时间）
                if isWideCanvas {
                    HStack(spacing: DesignTokens.Spacing.small) {
                        pageCountBadge
                        Spacer(minLength: DesignTokens.Spacing.tiny)
                        lastEditedLabel
                    }
                } else {
                    VStack(alignment: .leading, spacing: DesignTokens.Spacing.tiny) {
                        pageCountBadge
                        lastEditedLabel
                    }
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .frame(height: DesignTokens.Metrics.notebookCardHeight)
            .borderedCardStyle(
                horizontalPadding: DesignTokens.Spacing.small,
                verticalPadding: DesignTokens.Spacing.small,
                backgroundOpacity: DesignTokens.Opacity.dim,
                cornerRadius: DesignTokens.Spacing.cardRadius
            )
            .overlay(
                RoundedRectangle(cornerRadius: DesignTokens.Spacing.cardRadius, style: .continuous)
                    .strokeBorder(.primary.opacity(DesignTokens.Opacity.faint), lineWidth: 0.5)
            )
            .shadow(
                color: idiom == .mac ? .clear : .primary.opacity(DesignTokens.Opacity.light),
                radius: idiom == .mac ? .zero : DesignTokens.SystemShadow.radiusMedium
            )
            .contentShape(RoundedRectangle(cornerRadius: DesignTokens.Spacing.cardRadius, style: .continuous))
        }
        // 绑定 Task 2 微动效交互的核心成果，使用户物理压下卡片时得到即时的 Spring 回弹与下沉反馈
        .buttonStyle(AppCardButtonStyle())
        // 宽画布（Mac / iPad 横屏 / iPhone Duo 展开态）卡片右上角直接暴露编辑与删除快捷入口（放在 Button 外层避免吞掉点击）
        .overlay(alignment: .topTrailing) {
            if isWideCanvas {
                macQuickActions
                    .padding(DesignTokens.Spacing.medium)
            }
        }
        // 将 hover 缩放与右键菜单放在 Button 外层，避免 macOS 下 label 内联手势吞掉首次点击
        .scaleOnHover()
        .contextMenu { NotebookContextMenu(notebook: notebook, viewModel: viewModel) }
        .accessibilityIdentifier("UITest_EnterVault_\(notebook.id.uuidString.prefix(8))")
        .accessibilityAddTraits(.isButton)
        .accessibilityElement(children: .combine)
        .accessibilityLabel("\(notebook.name)\(L10n.Accessibility.notebookCardLabel)")
        .accessibilityValue(notebook.description ?? L10n.Vault.defaultDescription)
        .accessibilityHint("\(L10n.Vault.lastEdited) \(notebook.updatedAt.formatted(.relative(presentation: .numeric)))\(L10n.Accessibility.notebookCardHint)")
    }
    
    /// Mac 卡片右上角编辑与删除快捷按钮组
    private var macQuickActions: some View {
        HStack(spacing: DesignTokens.Spacing.tiny) {
            Button {
                viewModel.prepareEdit(notebook)
            } label: {
                Image(systemName: DesignTokens.Icons.edit)
                    .font(.caption.weight(.semibold))
                    .foregroundStyle(isHoveringEdit ? Color.appAccent : .appSecondary)
                    .frame(width: DesignTokens.IconSize.large, height: DesignTokens.IconSize.large)
                    .background(
                        Circle()
                            .fill(isHoveringEdit ? Color.appAccent.opacity(DesignTokens.Opacity.subtle) : Color.appCard.opacity(DesignTokens.Opacity.solid))
                    )
                    .overlay(
                        Circle()
                            .stroke(Color.appBorder.opacity(DesignTokens.Opacity.prominent), lineWidth: DesignTokens.SystemStroke.hairline)
                    )
                    .contentShape(Circle())
            }
            .buttonStyle(.plain)
            .help(L10n.Vault.edit)
            .accessibilityLabel(L10n.Vault.edit)
            .onHoverIfAvailable { isHoveringEdit = $0 }

            Button(role: .destructive) {
                viewModel.deleteNotebook(id: notebook.id)
            } label: {
                Image(systemName: DesignTokens.Icons.delete)
                    .font(.caption.weight(.semibold))
                    .foregroundStyle(isHoveringDelete ? Color.theme.red : .appSecondary)
                    .frame(width: DesignTokens.IconSize.large, height: DesignTokens.IconSize.large)
                    .background(
                        Circle()
                            .fill(isHoveringDelete ? Color.theme.red.opacity(DesignTokens.Opacity.subtle) : Color.appCard.opacity(DesignTokens.Opacity.solid))
                    )
                    .overlay(
                        Circle()
                            .stroke(Color.appBorder.opacity(DesignTokens.Opacity.prominent), lineWidth: DesignTokens.SystemStroke.hairline)
                    )
                    .contentShape(Circle())
            }
            .buttonStyle(.plain)
            .help(L10n.Vault.deleteNotebook)
            .accessibilityLabel(L10n.Vault.deleteNotebook)
            .onHoverIfAvailable { isHoveringDelete = $0 }
        }
    }

    /// 页面数量元信息（桌面端采用安静等宽数字，移动端保持胶囊）
    @ViewBuilder
    private var pageCountBadge: some View {
        if idiom == .mac {
            Text("\(notebook.pageCount) \(L10n.Vault.pageCountSuffix)")
                .font(.caption2.weight(.medium).monospacedDigit())
                .foregroundStyle(.appSecondary)
        } else {
            Label(
                "\(notebook.pageCount) \(L10n.Vault.pageCountSuffix)",
                systemImage: DesignTokens.Icons.document
            )
            .font(.caption2.weight(.semibold))
            .foregroundStyle(colorForVault)
            .padding(.horizontal, DesignTokens.Spacing.small)
            .padding(.vertical, DesignTokens.Spacing.atomic)
            .background(colorForVault.opacity(DesignTokens.Opacity.subtle))
            .clipShape(Capsule())
        }
    }

    /// 相对编辑时间标签（去除额外透明度叠加，提升深色卡片对比度）
    private var lastEditedLabel: some View {
        Text("\(L10n.Vault.lastEdited) \(notebook.updatedAt.formatted(.relative(presentation: .numeric)))")
            .font(.caption2.weight(.medium))
            .foregroundStyle(.appSecondary)
            .lineLimit(1)
    }

    /// 根据笔记本名称的稳定哈希自动计算底座主色调，确保不同笔记本具有差异化且跨进程一致的颜色
    private var colorForVault: Color {
        let colors: [Color] = [Color.theme.blue, Color.theme.purple, Color.theme.orange, Color.theme.green, Color.theme.pink, Color.theme.teal]
        let index = NotebookStableHash.index(for: notebook.name, count: colors.count)
        return colors[index]
    }
    
}
