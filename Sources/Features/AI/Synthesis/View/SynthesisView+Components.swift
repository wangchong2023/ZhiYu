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
                Button { exportAction(dismissOutput: true) } label: {
                    Image(systemName: DesignTokens.Icons.export)
                }
                .buttonStyle(.plain)
            }
        }
    }

    func exportAction(dismissOutput: Bool = false) {
        guard let doc = selectedDoc else { return }
        Task {
            do {
                let url = try await synthesisStore.exportSynthesisDocument(doc)
                await MainActor.run {
                    let exportedURL = IdentifiableURL(url: url)
                    HapticFeedback.shared.trigger(.success)
                    if dismissOutput {
                        // 用户可能在导出完成前已手动关闭输出 Sheet；此时直接呈现 PDF，避免 pendingPDFURL 残留到下次关闭时误弹旧文件
                        if showOutput {
                            pendingPDFURL = exportedURL
                            showOutput = false
                        } else {
                            self.pdfURL = exportedURL
                        }
                    } else {
                        self.pdfURL = exportedURL
                    }
                }
            } catch {
                await MainActor.run {
                    self.exportError = error.localizedDescription
                    self.showExportError = true
                }
            }
        }
    }

    /// 提示词工坊入口按钮（统一胶囊样式）
    var promptWorkshopButton: some View {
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
            .padding(.horizontal, DesignTokens.Spacing.medium)
            .padding(.vertical, DesignTokens.Spacing.tightPadding)
            .background(Color.appAccent.opacity(DesignTokens.Opacity.subtle))
            .clipShape(Capsule())
            .overlay(
                Capsule()
                    .strokeBorder(Color.appAccent.opacity(DesignTokens.Opacity.glass), lineWidth: DesignTokens.SystemStroke.hairline)
            )
        }
        .buttonStyle(.plain)
    }

    /// 渲染知识合成快捷操作入口网格与提示词工坊弹窗
    func synthesisEntryView(
        columns: Int,
        style: SynthesisActionStyle = .gridTile,
        wrapsInContainer: Bool = true
    ) -> some View {
        VStack(alignment: .leading, spacing: DesignTokens.Spacing.medium) {
            AppSectionHeader(
                title: L10n.AI.Synthesis.actions,
                icon: DesignTokens.Icons.wand,
                trailing: AnyView(
                    Group {
                        if style == .gridTile {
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
                        } else {
                            promptWorkshopButton
                        }
                    }
                )
            )
            .padding(.horizontal, DesignTokens.Spacing.tiny)

            let grid = AppAdaptiveGrid(
                desktopColumns: columns,
                spacing: style == .studioCard ? DesignTokens.Spacing.standardPadding : DesignTokens.Spacing.medium
            ) {
                ForEach(SynthesisStore.SynthesisType.allCases) { type in
                    SynthesisActionButton(
                        type: type,
                        store: store,
                        style: style,
                        showNoPagesAlert: $showNoPagesAlert,
                        showLimitAlert: $showLimitAlert,
                        showLLMAlert: $showLLMAlert,
                        selectedFilterType: $selectedFilterType,
                        selectedDoc: $selectedDoc,
                        showOutput: $showOutput
                    )
                }
            }

            if wrapsInContainer {
                grid.appContainer(padding: true)
            } else {
                grid
            }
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
