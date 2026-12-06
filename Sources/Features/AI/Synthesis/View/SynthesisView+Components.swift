//
//  SynthesisView+Components.swift
//  ZhiYu
//
//  Created by Antigravity on 2026/12/04.
//  Copyright © 2026 WangChong. All rights reserved.
//
//  系统层级：[L3] 表现层
//  核心职责：提供 SynthesisView 输出详情弹窗、导出逻辑、合成操作入口网格与列表内边距辅助。
//

import SwiftUI
import UFPCore
import Dependencies
import UFPDesignSystem

extension SynthesisView {
    var outputSheet: some View {
        AppSheetContainer(title: selectedDoc?.name ?? L10n.AI.Synthesis.title, mode: .inspector()) {
            Group {
                if let doc = selectedDoc {
                    SynthesisOutputContent(doc: doc)
                }
            }
            .safeAreaInset(edge: .bottom) {
                if let doc = selectedDoc, !doc.sourcePageIDs.isEmpty {
                    SynthesisSourcePagesBar(
                        sourcePageIDs: doc.sourcePageIDs,
                        store: store,
                        onNavigate: { pageID in
                            showOutput = false
                            if store.pages.contains(where: { $0.id == pageID }) {
                                router.selectedTab = .knowledge
                                Task { @MainActor in
                                    try? await Task.sleep(nanoseconds: AppConstants.Keys.ImportLimits.navigationTransitionDelayNS)
                                    router.navigateToPage(id: pageID)
                                }
                            } else {
                                toastManager.show(type: .info, message: L10n.AI.Synthesis.Error.pageNotFound)
                            }
                        }
                    )
                }
            }
        } headerActions: {
            HStack(spacing: DesignTokens.Spacing.small) {
                Button {
                    if let doc = selectedDoc {
                        AppPasteboard.string = doc.content
                        HapticFeedback.shared.trigger(.success)
                    }
                } label: {
                    Image(systemName: DesignTokens.Icons.copy)
                }
                .buttonStyle(.plain)
                Button { exportAction() } label: {
                    Image(systemName: DesignTokens.Icons.export)
                }
                .buttonStyle(.plain)
            }
        }
    }

    func exportAction() {
        guard let doc = selectedDoc else { return }
        Task {
            do {
                let url = try await synthesisStore.exportSynthesisDocument(doc)
                await MainActor.run {
                    self.pdfURL = IdentifiableURL(url: url)
                    HapticFeedback.shared.trigger(.success)
                }
            } catch {
                await MainActor.run {
                    self.exportError = error.localizedDescription
                    self.showExportError = true
                }
            }
        }
    }

    /// 渲染知识合成快捷操作入口网格与提示词工坊弹窗
    func synthesisEntryView(columns: Int) -> some View {
        VStack(alignment: .leading, spacing: DesignTokens.Spacing.medium) {
            AppSectionHeader(
                title: L10n.AI.Synthesis.actions,
                icon: DesignTokens.Icons.wand,
                trailing: AnyView(
                    Button(action: {
                        HapticFeedback.shared.trigger(.selection)
                        showPromptWorkshop = true
                    }) {
                        HStack(spacing: DesignTokens.Spacing.tiny) {
                            Image(systemName: DesignTokens.Icons.promptWorkshop)
                            Text(L10n.AI.Prompt.Factory.title)
                                .font(.caption.bold())
                        }
                        .foregroundStyle(Color.appAccent)
                    }
                    .buttonStyle(.plain)
                )
            )
            .padding(.horizontal, DesignTokens.Spacing.tiny)

            AppAdaptiveGrid(
                desktopColumns: columns,
                spacing: DesignTokens.Spacing.medium
            ) {
                ForEach(SynthesisStore.SynthesisType.allCases) { type in
                    SynthesisActionButton(
                        type: type,
                        store: store,
                        showNoPagesAlert: $showNoPagesAlert,
                        showLimitAlert: $showLimitAlert,
                        showLLMAlert: $showLLMAlert,
                        selectedFilterType: $selectedFilterType,
                        selectedDoc: $selectedDoc,
                        showOutput: $showOutput
                    )
                }
            }
            .appContainer(padding: true)
        }
        .appAdaptiveSheet(isPresented: $showPromptWorkshop, preset: .standard) {
            AppSheetContainer(title: L10n.AI.Prompt.Factory.title, mode: .inspector()) {
                PromptWorkshopView()
            }
        }
    }
}

// MARK: - 列表行内边距辅助
extension View {
    /// 标准列表行内边距（消除 SynthesisView 内重复的 listRowInsets + listRowBackground 链）
    func standardListRowInsets() -> some View {
        self.listRowInsets(EdgeInsets(top: 0, leading: DesignTokens.Spacing.standardPadding, bottom: DesignTokens.Spacing.loosePadding, trailing: DesignTokens.Spacing.standardPadding))
            .listRowBackground(Color.clear)
    }

    /// 紧凑列表行内边距（bottom=0，用于空状态与条目行）
    func compactListRowInsets() -> some View {
        self.listRowInsets(EdgeInsets(top: 0, leading: DesignTokens.Spacing.standardPadding, bottom: 0, trailing: DesignTokens.Spacing.standardPadding))
    }
}
