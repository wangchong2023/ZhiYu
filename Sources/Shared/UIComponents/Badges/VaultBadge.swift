//
//  VaultBadge.swift
//  ZhiYu
//
//  Created by Antigravity on 2026/05/23.
//  Copyright © 2026 WangChong. All rights reserved.
//
//  系统层级：[Shared] 共享标准层
//  核心职责：可复用 UI 组件库：编辑器、卡片、加载态、空状态等通用视图。
//
import SwiftUI
import UFPCore
import Dependencies
import UFPDesignSystem

/// 笔记本标识与快速切换组件
/// 采用平台感知的交互模式：
/// - 指针/触控设备：显示下拉菜单 (Menu)
/// - 旋钮/紧凑设备：显示纯展示标签 (Label)
struct VaultBadge: View {
    @Environment(VaultService.self) var vaultService
    @Dependency(\.appEnvironment) var platformEnv
    @Environment(\.interfaceIdiom) private var idiom
    @Environment(Router.self) private var router
    @State private var showsNotebookPicker = false

    @Dependency(\.vaultBadgeInteractionPolicy) private var interactionPolicy: any VaultBadgeInteractionPolicyProtocol

    /// 交互策略决策是否采用直通点击按钮
    private var usesPassthroughButton: Bool {
        interactionPolicy.isDirectButton
    }
    
    var body: some View {
        if let currentVault = vaultService.currentVault {
            adaptiveContainer(currentVault: currentVault)
        } else {
            EmptyView()
        }
    }
    
    @ViewBuilder
    private func adaptiveContainer(currentVault: Vault) -> some View {
        if platformEnv.interactionStyle == InteractionStyle.crown {
            // 旋钮/紧凑设备：仅显示标签，不支持下拉菜单
            badgeLabel(currentVault: currentVault)
        } else if idiom == .mac {
            Button {
                showsNotebookPicker.toggle()
            } label: {
                badgeLabel(currentVault: currentVault)
            }
            .vaultBadgeStyling(name: currentVault.name)
            .popover(isPresented: $showsNotebookPicker) {
                notebookPicker(currentVault: currentVault)
            }
        } else if usesPassthroughButton {
            Button {
                withAnimation(.appStandard) {
                    vaultService.exitVault()
                }
            } label: {
                badgeLabel(currentVault: currentVault)
            }
            .vaultBadgeStyling(name: currentVault.name)
            .help(L10n.Vault.backToHub)
        } else {
            Menu {
                Button(action: {
                    withAnimation(.appStandard) {
                        vaultService.exitVault()
                    }
                }) {
                    Label(L10n.Vault.backToHub, systemImage: DesignTokens.Icons.backToHub)
                }
                .accessibilityIdentifier("vaultBackToHubButton")
            } label: {
                badgeLabel(currentVault: currentVault)
            }
            .vaultBadgeStyling(name: currentVault.name)
        }
    }
    
    private func notebookPicker(currentVault: Vault) -> some View {
        VStack(alignment: .leading, spacing: DesignTokens.Spacing.small) {
            Button {
                showsNotebookPicker = false
                withAnimation(.appStandard) {
                    vaultService.exitVault()
                }
            } label: {
                Label(L10n.Vault.backToHub, systemImage: DesignTokens.Icons.backToHub)
            }
            .accessibilityIdentifier("vaultBackToHubButton")

            Divider()
            ViewThatFits(in: .vertical) {
                notebookRows(currentVault: currentVault)
                ScrollView {
                    notebookRows(currentVault: currentVault)
                }
            }
        }
        .padding(DesignTokens.Spacing.standardPadding)
        .frame(width: DesignTokens.Spacing.Sidebar.popoverDefaultWidth)
        .frame(maxHeight: DesignTokens.Spacing.Sidebar.popoverDefaultWidth)
        .fixedSize(horizontal: false, vertical: true)
    }

    private func notebookRows(currentVault: Vault) -> some View {
        VStack(alignment: .leading, spacing: DesignTokens.Spacing.small) {
            ForEach(vaultService.vaults) { notebook in
                Button {
                    showsNotebookPicker = false
                    router.openNotebook(notebook, using: vaultService)
                } label: {
                    HStack {
                        Text(notebook.name)
                            .lineLimit(1)
                        Spacer()
                        if notebook.id == currentVault.id {
                            Image(systemName: DesignTokens.Icons.check)
                        }
                    }
                    .contentShape(Rectangle())
                }
                .disabled(notebook.id == currentVault.id)
                .accessibilityIdentifier("vaultChoice_\(notebook.id)")
            }
        }
    }

    @ViewBuilder
    private func badgeLabel(currentVault: any VaultProtocol) -> some View {
        HStack(spacing: DesignTokens.Spacing.tiny) {
            Image(systemName: DesignTokens.Icons.booksVerticalFill)
                .imageScale(.small)
                .foregroundStyle(.primary)

            Text(currentVault.name)
                .font(.system(size: DesignTokens.Typography.bodyFontSize, weight: .bold))
                .foregroundStyle(.primary)
                .lineLimit(1)
                .truncationMode(.tail)

            if idiom == .mac || (platformEnv.interactionStyle != InteractionStyle.crown && !usesPassthroughButton) {
                Image(systemName: DesignTokens.Icons.chevronUpDown)
                    .imageScale(.small)
                    .foregroundStyle(.primary.opacity(DesignTokens.Opacity.disabled))
            }
        }
        .frame(maxWidth: idiom == .mac ? nil : DesignSystem.Gallery.cardMinWidth, alignment: .leading)
        .padding(.vertical, DesignTokens.Spacing.tightPadding)
        .padding(.horizontal, DesignTokens.Spacing.small)
        .foregroundStyle(.primary)
    }
}

// MARK: - VaultBadge 样式修饰符
private extension View {
    /// 统一的 VaultBadge 按钮样式修饰符，消除 passthroughButton / Menu 两处重复的 buttonStyle + tint + accessibilityLabel + accessibilityIdentifier 链。
    func vaultBadgeStyling(name: String) -> some View {
        self
            .buttonStyle(.plain)
            .tint(.primary)
            .accessibilityLabel("\(L10n.Vault.label): \(name)")
            .accessibilityIdentifier("vaultBadgeButton")
    }
}
