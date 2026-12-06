//
//  PromptWorkshopView.swift
//  ZhiYu
//
//  Created by Antigravity on 2026/05/23.
//  Copyright © 2026 WangChong. All rights reserved.
//
//  系统层级：[L3] 表现层
//  核心职责：构建 PromptWorkshop 界面的 UI 视图层组件。
//
import SwiftUI
import Dependencies
import UFPDesignSystem

struct PromptWorkshopView: View {
    /// 全局提示词管理服务
    @Dependency(\.promptService) private var promptService
    
    /// 视图 dismiss 环境变量
    @Environment(\.dismiss) private var dismiss
    
    /// 全局主题管理器，用于获取统一的高级毛玻璃背景
    @Environment(ThemeManager.self) var themeManager

    @Environment(\.interfaceIdiom) private var idiom

    @State private var isIntroExpanded = true
    @State private var isMindmapExpanded = false
    @State private var isQuizExpanded = false
    @State private var isSlidesExpanded = false
    @State private var isReportExpanded = false
    @State private var showResetAlert = false

    /// 功能简介描述文本（消除 watch/非 watch 分支重复）
    private var introDescriptionText: some View {
        Text(L10n.AI.Prompt.Workshop.Intro.desc)
            .font(.subheadline)
            .foregroundStyle(.appSecondary)
    }

    var body: some View {
        @Bindable var bindablePromptService = promptService
        if idiom == .watch {
            WatchFeaturePlaceholderView(placeholderMessage: L10n.Watch.promptWorkshopPlaceholder)
        } else {
            Form {
                // ── 认知补全：功能简介 (可收缩) ──
                Section {
                    if idiom == .watch {
                        VStack(alignment: .leading, spacing: DesignTokens.Spacing.medium) {
                            Label(L10n.AI.Prompt.Workshop.Intro.title, systemImage: DesignTokens.Icons.promptWorkshop)
                                .font(.headline)
                                .foregroundStyle(.appAccent)
                            introDescriptionText
                        }
                    } else {
                        DisclosureGroup(isExpanded: $isIntroExpanded) {
                            VStack(alignment: .leading, spacing: DesignTokens.Spacing.medium) {
                                introDescriptionText
                                    .lineSpacing(4)
                                    .padding(.top, DesignTokens.Spacing.tiny)
                            }
                            .frame(maxWidth: .infinity, alignment: .leading)
                        } label: {
                            HStack(spacing: DesignTokens.Spacing.medium) {
                                Image(systemName: DesignTokens.Icons.promptWorkshop)
                                    .font(.title3)
                                    .foregroundStyle(.appAccent)
                                Text(L10n.AI.Prompt.Workshop.Intro.title)
                                    .font(.headline)
                            }
                        }
                    }
                }
                .appListRowBackground() // 适配全局毛玻璃背景

                // ── 模块 1：我的快捷指令 (默认展开) ──
                Section {
                    ForEach($bindablePromptService.userShortcuts) { $item in
                        HStack {
                            TextField(
                                "",
                                text: $item.text,
                                prompt: Text(L10n.AI.Prompt.workshop.input.placeholder)
                            )
                            .labelsHidden()
                            .font(.subheadline)

                            if promptService.userShortcuts.count > 1 {
                                Image(systemName: DesignTokens.Icons.line3Horizontal)
                                    .foregroundStyle(.appSecondary.opacity(DesignTokens.Opacity.soft))
                            }
                        }
                    }
                    .onDelete { indices in
                        promptService.userShortcuts.remove(atOffsets: indices)
                    }
                    .onMove { from, to in
                        promptService.userShortcuts.move(fromOffsets: from, toOffset: to)
                    }

                    Button(action: {
                        promptService.userShortcuts.append(ShortcutItem(text: L10n.AI.Prompt.workshop.add))
                    }) {
                        Label(L10n.AI.Prompt.workshop.add, systemImage: DesignTokens.Icons.plusCircle)
                            .font(.subheadline)
                            .foregroundStyle(.appAccent)
                    }
                } header: {
                    Label(L10n.AI.Prompt.workshop.shortcuts.title, systemImage: DesignTokens.Icons.pinFill)
                } footer: {
                    Text(L10n.AI.Prompt.workshop.shortcuts.footer)
                }
                .appListRowBackground() // 适配全局毛玻璃背景

                // ── 模块 2：恢复默认选项 ──
                Section {
                    Button(role: .destructive, action: { showResetAlert = true }) {
                        HStack {
                            Spacer()
                            Text(L10n.AI.Prompt.reset.factory)
                            Spacer()
                        }
                    }
                }
                .appListRowBackground() // 适配全局毛玻璃背景
            }
            .appGroupedFormStyle()
            .scrollContentBackground(.hidden) // 隐藏 Form 默认背景，透出外层单层主题渐变
            .tint(Color.appAccent)
            .onDisappear {
                promptService.save()
                HapticFeedback.shared.trigger(.success)
            }
            .alert(L10n.AI.Prompt.resetConfirm, isPresented: $showResetAlert) {
                Button(L10n.Common.reset, role: .destructive) {
                    promptService.reset()
                }
                Button(L10n.Common.cancel, role: .cancel) {}
            } message: {
                Text(L10n.AI.Prompt.resetWarning)
            }
        }
    }
}
