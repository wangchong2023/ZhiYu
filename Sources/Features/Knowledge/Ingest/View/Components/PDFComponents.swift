//
//  PDFComponents.swift
//  ZhiYu
//
//  Created by Antigravity on 2026/05/23.
//  Copyright © 2026 WangChong. All rights reserved.
//
//  系统层级：[L3] 表现层
//  核心职责：知识摄入：文档导入、URL 抓取、OCR 扫描、PDF 解析。
//
import SwiftUI
import ZhiYuDomain
#if canImport(PDFKit)
import PDFKit
import UFPDesignSystem
#endif

// MARK: - PDF 组件私有常量
private enum PDFUIConstants {
    static let pageRangeFieldWidth: CGFloat = DesignTokens.Metrics.pdfPageRangeFieldWidth
    static let previewMaxHeight: CGFloat = DesignTokens.Metrics.pdfPreviewMaxHeight
    static let previewLineLimit: Int = Int(DesignTokens.SystemSpacing.elementLarge)
    static let pageStartPlaceholder: String = "1"
}

// MARK: - PDF 页码安全计算工具
enum PDFPageRangeCalculator {
    /// 计算安全的 PDF 页码范围（0-indexed）
    /// - Parameters:
    ///   - pageStart: 用户输入的起始页（1-indexed）
    ///   - pageEnd: 用户输入的终止页（1-indexed）
    ///   - pageCount: PDF 总页数
    /// - Returns: 安全的 0-indexed Range，如果输入无效则返回 nil
    static func calculateSafeRange(pageStart: Int, pageEnd: Int, pageCount: Int) -> Range<Int>? {
        guard pageCount > 0, pageEnd > 0, pageStart <= pageEnd else { return nil }
        let clampedStart = max(0, pageStart - 1)
        let clampedEnd = min(pageCount, pageEnd)
        guard clampedStart < clampedEnd else { return nil }
        return clampedStart..<clampedEnd
    }
}

// MARK: - PDF Ingest Sheet
/// PDF 资料入库配置面板组件
/// 负责配置 PDF 内容的提取方式（全文、范围或仅高亮），并设定目标 知识库 页面的元数据
struct PDFIngestSheet: View {
    let documentInfo: PDFDocumentInfo
    @Environment(AppStore.self) var store
    @Bindable var ingestStore: IngestStore
    #if canImport(PDFKit)
    let pdfDocument: PDFKit.PDFDocument?
    #endif
    
    @State private var ingestMode: PDFIngestMode = .fullText
    @State private var pageStart = 1
    @State private var pageEnd = 1
    @State private var targetType = PageType.source
    @State private var targetTitle = ""
    @State private var previewText = ""
    @State private var isLoadingPreview = false
    @Environment(\.dismiss) private var dismiss
    
    var body: some View {
        AppSheetContainer(
            title: L10n.Ingest.PDF.ingestToKnowledge,
            mode: .form(
                primaryTitle: L10n.Ingest.PDF.ingest,
                isPrimaryDisabled: targetTitle.isEmpty || isLoadingPreview,
                onPrimary: {
                    Task {
                        await ingestContent()
                    }
                }
            )
        ) {
            Form {
                targetSection
                    .appListRowBackground()
                rangeSection
                    .appListRowBackground()
                highlightsSection
                    .appListRowBackground()
                previewSection
                    .appListRowBackground()
            }
            .appGroupedFormStyle()
            .scrollContentBackground(.hidden)
            .onAppear {
                targetTitle = documentInfo.title
                pageEnd = documentInfo.pageCount
                updatePreview()
            }
            .onChange(of: ingestMode) { updatePreview() }
            .onChange(of: pageStart) { updatePreview() }
            .onChange(of: pageEnd) { updatePreview() }
        }
    }
    
    // MARK: - Target Section
    private var targetSection: some View {
        Section {
            TextField(L10n.Ingest.PDF.pageTitle, text: $targetTitle)
                .foregroundStyle(.appText)
            
            Picker(L10n.Ingest.PDF.pageType, selection: $targetType) {
                // 遍历用户可见页面类型，屏蔽 raw 选项
                ForEach(PageType.allVisibleCases, id: \.self) { type in
                    Text(type.displayName).tag(type)
                }
            }
        } header: {
            Text(L10n.Ingest.PDF.targetPage)
        }
    }
    
    // MARK: - Range Section
    private var rangeSection: some View {
        Section {
            Picker(L10n.Ingest.PDF.extractionMethod, selection: $ingestMode) {
                Text(L10n.Ingest.PDF.fullText).tag(PDFIngestMode.fullText)
                Text(L10n.Ingest.PDF.pageRange).tag(PDFIngestMode.pageRange)
                Text(L10n.Ingest.PDF.highlightsOnly).tag(PDFIngestMode.highlights)
            }
            .labelsHidden()
            .segmentedPickerStyleIfAvailable()

            if ingestMode == .pageRange {
                HStack {
                    Text(L10n.Ingest.PDF.fromPage)
                    TextField(PDFUIConstants.pageStartPlaceholder, value: $pageStart, format: .number)
                        .adaptiveNumberPadKeyboard()
                        .frame(width: PDFUIConstants.pageRangeFieldWidth)
                    Text(L10n.Ingest.PDF.toPage)
                    TextField("\(documentInfo.pageCount)", value: $pageEnd, format: .number)
                        .adaptiveNumberPadKeyboard()
                        .frame(width: PDFUIConstants.pageRangeFieldWidth)
                    Text(L10n.Ingest.PDF.page)
                }
                .foregroundStyle(.appText)
            }
        } header: {
            Text(L10n.Ingest.PDF.extractionRange)
        }
    }

    // MARK: - Highlights Section
    @ViewBuilder
    private var highlightsSection: some View {
        if ingestMode == .highlights && documentInfo.highlights.isEmpty {
            Section {
                Text(L10n.Ingest.PDF.noHighlights)
                    .font(.caption)
                    .foregroundStyle(.appSecondary)
            }
        }
    }

    // MARK: - Preview Section
    private var previewSection: some View {
        Section {
            ScrollView {
                if isLoadingPreview {
                    ProgressView()
                        .padding()
                } else {
                    Text(previewText)
                        .font(.caption)
                        .foregroundStyle(.appSecondary)
                        .lineLimit(PDFUIConstants.previewLineLimit)
                }
            }
            .frame(maxHeight: PDFUIConstants.previewMaxHeight)
        } header: {
            Text(L10n.Ingest.PDF.contentPreview)
        }
    }

    // MARK: - Update Preview
    private func updatePreview() {
        Task {
            isLoadingPreview = true
            defer { isLoadingPreview = false }

            switch ingestMode {
            case .fullText:
                #if canImport(PDFKit)
                guard let pdfDoc = pdfDocument, let url = pdfDoc.documentURL else {
                    previewText = L10n.Ingest.PDF.cannotLoadPDF
                    return
                }
                let text = await ingestStore.extractPDFText(from: url, pageRange: 0..<min(PDFConstants.previewPageCount, pdfDoc.pageCount))
                previewText = String(text.prefix(PDFConstants.previewTextLength))
                #else
                previewText = L10n.Ingest.PDF.notSupportedDesc
                #endif
            case .pageRange:
                #if canImport(PDFKit)
                guard let pdfDoc = pdfDocument, let url = pdfDoc.documentURL else {
                    previewText = ""
                    return
                }
                guard let range = PDFPageRangeCalculator.calculateSafeRange(
                    pageStart: pageStart,
                    pageEnd: pageEnd,
                    pageCount: pdfDoc.pageCount
                ) else {
                    previewText = ""
                    return
                }
                let text = await ingestStore.extractPDFText(from: url, pageRange: range)
                previewText = String(text.prefix(PDFConstants.previewTextLength))
                #else
                previewText = ""
                #endif
            case .highlights:
                let texts = documentInfo.highlights.map { $0.text }
                previewText = String(texts.joined(separator: "\n\n").prefix(PDFConstants.previewTextLength))
            }
        }
    }
    
    // MARK: - Ingest Content
    private func ingestContent() async {
        var content = ""

        switch ingestMode {
        case .fullText:
            #if canImport(PDFKit)
            if let pdfDoc = pdfDocument, let url = pdfDoc.documentURL {
                content = await ingestStore.extractPDFText(from: url)
            }
            #endif
        case .pageRange:
            #if canImport(PDFKit)
            if let pdfDoc = pdfDocument, let url = pdfDoc.documentURL {
                if let range = PDFPageRangeCalculator.calculateSafeRange(
                    pageStart: pageStart,
                    pageEnd: pageEnd,
                    pageCount: pdfDoc.pageCount
                ) {
                    content = await ingestStore.extractPDFText(from: url, pageRange: range)
                } else {
                    // 非法页码范围回退全文，避免构造非法 Range 崩溃
                    content = await ingestStore.extractPDFText(from: url)
                }
            }
            #endif
        case .highlights:
            content = documentInfo.highlights.map { highlight in
                var text = "> \(highlight.text)"
                if !highlight.note.isEmpty {
                    text += "\n\n\(L10n.Ingest.PDF.noteLabel) \(highlight.note)"
                }
                return text
            }.joined(separator: "\n\n---\n\n")
        }

        Task {
            _ = await store.createPage(
                title: targetTitle,
                pageType: targetType,
                content: content,
                tags: [PDFConstants.ingestTag, L10n.Common.LogAction.ingest]
            )
            store.addLog(action: .importPDF, target: targetTitle, details: L10n.Ingest.pdfIngestModeFormat(ingestMode.rawValue))
            await store.saveToDisk()
            dismiss()
        }
    }
}

// MARK: - PDF Document Row
/// PDF 文档列表行组件
/// 负责展示 PDF 文件的基本元数据（标题、页数、高亮统计）及预览图标
struct PDFDocumentRow: View {
    let doc: PDFDocumentInfo
    
    var body: some View {
        HStack(spacing: DesignTokens.Spacing.medium) { // 12
            pdfIcon
            docInfo
            Spacer()
            Image(systemName: DesignTokens.Icons.forward)
                .font(.caption)
                .foregroundStyle(.appSecondary)
        }
        .padding(.vertical, DesignTokens.Spacing.tiny) // 4
    }
    
    private var pdfIcon: some View {
        RoundedRectangle(cornerRadius: DesignTokens.Spacing.microRadius)
            .fill(Color.appAccent.opacity(DesignTokens.Opacity.glass)) // 0.15
            .frame(width: DesignTokens.Spacing.iconDisplay, height: DesignTokens.Spacing.iconDisplay + DesignTokens.Spacing.standardPadding) // 48, 64
            .overlay(
                VStack(spacing: DesignTokens.Spacing.tiny) { // 4
                    Image(systemName: DesignTokens.Icons.docRichtext)
                        .font(.title3)
                        .foregroundStyle(.appAccent)
                    Text("\(doc.pageCount)")
                        .font(.caption2.weight(.bold))
                        .foregroundStyle(.appAccent)
                }
            )
    }
    
    private var docInfo: some View {
        VStack(alignment: .leading, spacing: DesignTokens.Spacing.atomic * 2) { // 4
            Text(doc.title)
                .font(.subheadline.weight(.medium))
                .foregroundStyle(.appText)
                .lineLimit(1)
            
            HStack(spacing: DesignTokens.Spacing.small) { // 8
                Label(L10n.Ingest.pdfPageCountFormat(doc.pageCount), systemImage: DesignTokens.Icons.document)
                    .font(.caption)
                    .foregroundStyle(.appSecondary)
                
                Label(L10n.Ingest.pdfHighlightCountFormat(doc.highlights.count), systemImage: DesignTokens.Icons.highlighter)
                    .font(.caption)
                    .foregroundStyle(.appSecondary)
            }
            
            Text(doc.addedDate.formatted(Date.FormatStyle(date: .numeric, time: .omitted, locale: Localized.currentLocale)))
                .font(.caption2)
                .foregroundStyle(.appSecondary)
        }
    }
}

#if canImport(PDFKit)
// MARK: - PDF Preview Wrapper
/// PDF 预览包装器组件
/// 负责在 SwiftUI 中嵌入原生 PDFView 渲染引擎，支持文档加载与自动缩放
struct PDFPreviewWrapper: View {
    let url: URL

    var body: some View {
        PlatformViewBridge(
            make: { () -> PDFKit.PDFView in
                let pdfView = PDFKit.PDFView()
                pdfView.document = PDFKit.PDFDocument(url: url)
                pdfView.autoScales = true
                return pdfView
            },
            update: { (pdfView: PDFKit.PDFView) in
                if pdfView.document?.documentURL != url {
                    pdfView.document = PDFKit.PDFDocument(url: url)
                }
            }
        )
    }
}
#endif

// MARK: - Highlight Color Extension
extension Color {

    /// pdf高亮
    /// - Parameter name: name
    /// - Returns: 返回值
    static func pdfHighlight(_ name: String) -> Color {
        switch name {
        case FeatureConstants.MockColorName.yellow: return Color.theme.yellow
        case FeatureConstants.MockColorName.green: return Color.theme.green
        case FeatureConstants.MockColorName.blue: return Color.theme.blue
        case FeatureConstants.MockColorName.pink: return Color.theme.pink
        case FeatureConstants.MockColorName.purple: return Color.theme.purple
        default: return Color.theme.yellow
        }
    }
}
