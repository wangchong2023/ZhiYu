//
//  IngestViewComponents.swift
//  ZhiYu
//
//  Created by Antigravity on 2026/05/23.
//  Copyright © 2026 WangChong. All rights reserved.
//
//  系统层级：[L3] 表现层
//  核心职责：知识摄入：文档导入、URL 抓取、OCR 扫描、PDF 解析。
//
import SwiftUI
import UFPDesignSystem

/// 来源入口网格列数解析器（纯函数，支持三端断点单元测试）
enum IngestGridColumnResolver {
    static func columnCount(isWideCanvas: Bool, isRegularWidth: Bool) -> Int {
        if isWideCanvas {
            return FeatureConstants.IngestGrid.macColumns
        }
        if isRegularWidth {
            return FeatureConstants.IngestGrid.regularColumns
        }
        return FeatureConstants.IngestGrid.compactColumns
    }
}

// MARK: - Ingest Entry Cards Section
/// 导入入口卡片组组件
/// 负责展示文件导入、手动录入、网页导入、OCR 扫描等多种导入方式的启动网格
struct IngestEntryCardsSection: View {
    @Binding var showManualForm: Bool
    @Binding var showOCRScan: Bool
    @Binding var newType: PageType
    @Binding var showFileImporter: Bool
    @Binding var showVoiceNote: Bool
    @Binding var showURLImport: Bool
    let isLLMConfigured: Bool
    let onLLMNotConfigured: () -> Void
    @Environment(\.horizontalSizeClass) private var horizontalSizeClass
    @Environment(\.interfaceIdiom) private var idiom
    @Environment(\.isWideCanvas) private var isWideCanvas

    /// 响应式列配置：macOS / iPadOS 横屏单行 6 列紧凑排布，iPad 竖屏多列，iPhone 3×2 紧凑两行释放首屏空间
    private var columns: [GridItem] {
        let count = IngestGridColumnResolver.columnCount(
            isWideCanvas: isWideCanvas,
            isRegularWidth: horizontalSizeClass == .regular
        )
        return Array(repeating: GridItem(.flexible(), spacing: DesignTokens.Spacing.small), count: count)
    }

    var body: some View {
        LazyVGrid(columns: columns, spacing: DesignTokens.Spacing.medium) {
            // 1. File import card
            Button(action: {
                guard isLLMConfigured else { onLLMNotConfigured(); return }
                showFileImporter = true
            }) {
                entryCardContent(
                    title: L10n.Ingest.fileImport,
                    icon: DesignTokens.Icons.docBadgePlus,
                    color: Color.theme.blue
                )
            }
            .buttonStyle(AppCardButtonStyle())
            .accessibilityIdentifier("ingest.file")
            .accessibilityLabel(L10n.Ingest.fileImport)
            .accessibilityAddTraits(.isButton)

            // 2. Manual entry card
            Button(action: {
                guard isLLMConfigured else { onLLMNotConfigured(); return }
                showManualForm = true
            }) {
                entryCardContent(
                    title: L10n.Ingest.manualEntry,
                    icon: DesignTokens.Icons.pencilClipboard,
                    color: Color.theme.orange
                )
            }
            .buttonStyle(AppCardButtonStyle())
            .accessibilityIdentifier("ingest.manual")
            .accessibilityLabel(L10n.Ingest.manualEntry)
            .accessibilityAddTraits(.isButton)

            // 3. URL import card
            Button(action: {
                guard isLLMConfigured else { onLLMNotConfigured(); return }
                showURLImport = true
            }) {
                entryCardContent(
                    title: L10n.Ingest.urlImport,
                    icon: DesignTokens.Icons.link,
                    color: Color.theme.teal
                )
            }
            .buttonStyle(AppCardButtonStyle())
            .accessibilityIdentifier("ingest.url")
            .accessibilityLabel(L10n.Ingest.urlImport)
            .accessibilityAddTraits(.isButton)

            // 4. OCR entry card
            Button(action: {
                guard isLLMConfigured else { onLLMNotConfigured(); return }
                showOCRScan = true
            }) {
                entryCardContent(
                    title: L10n.Ingest.ocrScan,
                    icon: DesignTokens.Icons.ocr,
                    color: Color.theme.purple
                )
            }
            .buttonStyle(AppCardButtonStyle())
            .accessibilityIdentifier("ingest.ocr")
            .accessibilityLabel(L10n.Ingest.ocrScan)
            .accessibilityAddTraits(.isButton)

            // 5. Clipboard import card
            Button(action: {
                guard isLLMConfigured else { onLLMNotConfigured(); return }
                NotificationCenter.default.post(name: .importFromClipboard, object: nil)
            }) {
                entryCardContent(
                    title: L10n.Ingest.clipboardImport,
                    icon: DesignTokens.Icons.docOnClipboard,
                    color: Color.theme.green
                )
            }
            .buttonStyle(AppCardButtonStyle())
            .accessibilityIdentifier("ingest.clipboard")
            .accessibilityLabel(L10n.Ingest.clipboardImport)
            .accessibilityAddTraits(.isButton)

            // 6. Voice note card
            Button(action: {
                guard isLLMConfigured else { onLLMNotConfigured(); return }
                showVoiceNote = true
            }) {
                entryCardContent(
                    title: L10n.Ingest.voiceNote,
                    icon: DesignTokens.Icons.waveform,
                    color: Color.theme.red
                )
            }
            .buttonStyle(AppCardButtonStyle())
            .accessibilityIdentifier("ingest.voice")
            .accessibilityLabel(L10n.Ingest.voiceNote)
            .accessibilityAddTraits(.isButton)
        }
    }

    @ViewBuilder
    private func entryCardContent(title: String, icon: String, color: Color) -> some View {
        if isWideCanvas {
            HStack(spacing: DesignTokens.Spacing.small) {
                ZStack {
                    Circle()
                        .fill(color.opacity(DesignTokens.SystemOpacity.faint))
                        .frame(width: DesignTokens.Metrics.iconBoxSize, height: DesignTokens.Metrics.iconBoxSize)
                    Image(systemName: icon)
                        .font(.system(size: DesignTokens.Typography.subheadlineFontSize, weight: .semibold))
                        .foregroundStyle(color)
                }

                Text(title)
                    .font(.system(size: DesignTokens.Metrics.dashboardLabelSize, weight: .bold))
                    .foregroundStyle(.appText)
                    .lineLimit(1)
            }
            .frame(maxWidth: .infinity)
            .padding(.horizontal, DesignTokens.Spacing.small)
            .padding(.vertical, DesignTokens.Spacing.medium)
            .appMetricCardStyle(color: color, cornerRadius: DesignTokens.Spacing.standardRadius)
        } else {
            VStack(spacing: DesignTokens.Spacing.tiny) {
                ZStack {
                    Circle()
                        .fill(color.opacity(DesignTokens.SystemOpacity.faint))
                        .frame(width: DesignTokens.Metrics.iconBoxSize, height: DesignTokens.Metrics.iconBoxSize)
                    Image(systemName: icon)
                        .font(.system(size: DesignTokens.Typography.subheadlineFontSize, weight: .semibold))
                        .foregroundStyle(color)
                }
                
                Text(title)
                    .font(.caption.weight(.semibold))
                    .foregroundStyle(.appText)
                    .lineLimit(1)
                    .minimumScaleFactor(DesignTokens.Opacity.prominent)
                    .multilineTextAlignment(.center)
            }
            .frame(maxWidth: .infinity)
            .padding(.vertical, DesignTokens.Spacing.medium)
            .padding(.horizontal, DesignTokens.Spacing.tiny)
            .appMetricCardStyle(color: color, cornerRadius: DesignTokens.Spacing.standardRadius)
        }
    }
}
