//
//  IngestView+Editor.swift
//  ZhiYu
//
//  Created by Antigravity on 2026/12/04.
//  Copyright © 2026 WangChong. All rights reserved.
//
//  系统层级：[L3] 表现层
//  核心职责：提供 IngestView 手动导入 Markdown 编辑器及实时分屏预览子视图。
//

import SwiftUI
import UFPCore
import Dependencies
import UFPDesignSystem

extension IngestView {
    @ViewBuilder
    var manualContentEditorArea: some View {
        let effectiveMode: ManualEditorMode = (manualEditorMode == .split && !isWideCanvas) ? .edit : manualEditorMode
        switch effectiveMode {
        case .edit:
            rawTextEditorBox
        case .preview:
            liveMarkdownPreviewBox
        case .split:
            HStack(alignment: .top, spacing: DesignTokens.Spacing.medium) {
                rawTextEditorBox
                liveMarkdownPreviewBox
            }
        }
    }

    var rawTextEditorBox: some View {
        ZStack(alignment: .topLeading) {
            @Dependency(\.appEnvironment) var appEnv: any AppEnvironmentProtocol
            if appEnv.interactionStyle == InteractionStyle.crown {
                TextField("", text: $coordinator.newContent, axis: .vertical)
            } else {
                TextEditor(text: $coordinator.newContent)
                    .scrollContentBackground(.hidden)
                if coordinator.newContent.isEmpty {
                    Text(L10n.Editor.placeholder)
                        .foregroundStyle(.appSecondary)
                        .padding(DesignTokens.Spacing.small)
                        .allowsHitTesting(false)
                }
            }
        }
        .frame(maxWidth: .infinity, minHeight: Self.ingestPanelMinHeight)
        .background(Color.appCard)
        .clipShape(RoundedRectangle(cornerRadius: DesignTokens.Spacing.smallRadius))
    }

    var liveMarkdownPreviewBox: some View {
        ScrollView {
            FormattedMarkdownText(text: WikiLinkTextSanitizer.convertToQuoted(coordinator.newContent))
                .padding(DesignTokens.Spacing.medium)
                .frame(maxWidth: .infinity, alignment: .leading)
        }
        .frame(maxWidth: .infinity, minHeight: Self.ingestPanelMinHeight)
        .background(Color.appCard)
        .clipShape(RoundedRectangle(cornerRadius: DesignTokens.Spacing.smallRadius))
    }
}
