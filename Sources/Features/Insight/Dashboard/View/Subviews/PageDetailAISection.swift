//
//  PageDetailAISection.swift
//  ZhiYu
//
//  Created by Antigravity on 2026/05/23.
//  Copyright © 2026 WangChong. All rights reserved.
//
//  系统层级：[L3] 表现层
//  核心职责：仪表盘：页面列表、知识统计、每周洞察、回链视图。
//
import SwiftUI
import UFPCore
import Dependencies
import UFPDesignSystem

/// 页面详情 AI 结果展示区
struct PageDetailAISection: View {
    @Environment(AIWorkflowStore.self) var aiStore
    @Environment(Router.self) var router
    let page: KnowledgePage
    let onLinkTap: (String) -> Void
    var onMerge: ((String) async throws -> Void)?
    @Dependency(\.toastService) private var toastManager
    @State private var isMerging = false

    init(page: KnowledgePage, onLinkTap: @escaping (String) -> Void, onMerge: ((String) async throws -> Void)? = nil) {
        self.page = page
        self.onLinkTap = onLinkTap
        self.onMerge = onMerge
    }
    
    var body: some View {
        if aiStore.isProcessingPageAI || aiStore.activePageAIResult != nil {
            VStack(alignment: .leading, spacing: DesignTokens.Spacing.medium) {
                HStack {
                    Image(systemName: DesignTokens.Icons.sparkles)
                        .foregroundStyle(.appAccent)
                    Text(L10n.Knowledge.Page.AI.labOutput)
                        .font(.headline)
                        .foregroundStyle(.appText)
                    Spacer()
                    if !aiStore.isProcessingPageAI {
                        // 一键“合入正文”按钮：将生成的 AI 智能总结和行动项追加到该页面正文的末尾
                        if let result = aiStore.activePageAIResult {
                            Button(action: {
                                Task {
                                    guard let onMerge, !isMerging else { return }
                                    isMerging = true
                                    defer { isMerging = false }
                                    do {
                                        try await onMerge(result)
                                        HapticFeedback.shared.trigger(.success)
                                        aiStore.activePageAIResult = nil
                                    } catch {
                                        HapticFeedback.shared.trigger(.error)
                                        toastManager.show(type: .error, message: error.localizedDescription)
                                    }
                                }
                            }) {
                                Label(L10n.Common.appendToBody, systemImage: DesignTokens.Icons.squareAndArrowDown)
                                    .font(.caption)
                                    .foregroundStyle(.appAccent)
                            }
                            .disabled(isMerging || onMerge == nil)
                            .padding(.trailing, DesignTokens.Spacing.small)
                        }

                        if let result = aiStore.activePageAIResult, result.contains(SystemConstants.MarkdownSyntax.bulletDash) {
                            Button(action: {
                                _ = Task {
                                    @Dependency(\.workflowService) var workflowService
                                    try await workflowService.syncToReminders(text: result, title: page.title)
                                }
                            }) {
                                Label(L10n.Common.syncToReminders, systemImage: DesignTokens.Icons.checklist)
                                    .font(.caption)
                                    .foregroundStyle(.appAccent)
                            }
                            .padding(.trailing, DesignTokens.Spacing.small)
                        }
                        
                        Button(action: { 
                            AppPasteboard.string = aiStore.activePageAIResult
                            HapticFeedback.shared.trigger(.success)
                        }) {
                            Image(systemName: DesignTokens.Icons.copy)
                                .font(.caption)
                                .foregroundStyle(.appSecondary)
                        }
                        
                        Button(action: { aiStore.activePageAIResult = nil }) {
                            Image(systemName: DesignTokens.Icons.xmarkCircle)
                                .font(.caption)
                                .foregroundStyle(.appSecondary)
                        }
                    }
                }
                
                if aiStore.isProcessingPageAI {
                    VStack(alignment: .leading, spacing: DesignTokens.Spacing.medium) {
                        AppSkeleton(height: DesignTokens.IconSize.small).frame(width: DesignTokens.Metrics.sourceCardWidth)
                        AppSkeleton(height: 120)
                        AppSkeleton(height: 60)
                    }
                } else if let result = aiStore.activePageAIResult {
                    MarkdownRendererView(content: result, isPrivate: false, onLinkTap: onLinkTap)
                    .appContainer(padding: true)
                }
            }
            .padding()
            .transition(.move(edge: .bottom).combined(with: .opacity))
        }
    }
}
