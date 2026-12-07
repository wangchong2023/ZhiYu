//
//  PDFReaderView.swift
//  ZhiYu
//
//  Created by Antigravity on 2026/05/23.
//  Copyright © 2026 WangChong. All rights reserved.
//
//  系统层级：[L3] 表现层
//  核心职责：构建 PDFReader 界面的 UI 视图层组件。
//
import SwiftUI
#if canImport(PDFKit)
import PDFKit
#endif
import UniformTypeIdentifiers
import UFPDesignSystem

// MARK: - PDF Reader View (Full Screen)
struct PDFReaderView: View {
    let documentInfo: PDFDocumentInfo
    @Environment(AppStore.self) var store
    @Environment(IngestStore.self) var ingestStore
    @Environment(\.interfaceIdiom) private var idiom

    @State private var currentPage = 0
    @State private var highlights: [PDFHighlight] = []
    @State private var showHighlightPanel = false
    @State private var showIngestSheet = false
    @State private var selectedText = ""
    @State private var highlightColor = PDFHighlightColor.yellow.rawValue
    @State private var highlightNote = ""
    @State private var pdfDocument: PDFKit.PDFDocument?
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        if idiom == .watch {
            WatchFeaturePlaceholderView(placeholderMessage: L10n.Watch.pdfReaderPlaceholder)
        } else {
            NavigationStack {
                ZStack {
                    PageBackgroundView(accentColor: .appAccent)
                        .ignoresSafeArea()

                    VStack(spacing: 0) {
                        pdfContent
                        bottomBar
                    }
                }
                .navigationTitle(documentInfo.title)
                .appNavigationBarTitleDisplayMode(.inline)
                .appToolbarBackgroundHidden()
                .toolbar {
                    ToolbarItemGroup(placement: .automatic) {
                        Button(action: { showHighlightPanel.toggle() }) {
                            Image(systemName: showHighlightPanel ? DesignTokens.Icons.highlighterFill : DesignTokens.Icons.highlighter)
                        }

                        Button(action: { showIngestSheet = true }) {
                            Image(systemName: DesignTokens.Icons.arrowDownDoc)
                        }
                    }
                }
                .appAdaptiveSheet(isPresented: $showIngestSheet, preset: .standard) {
                    PDFIngestSheet(documentInfo: documentInfo, ingestStore: ingestStore, pdfDocument: pdfDocument)
                }
            }
            .onAppear {
                Task {
                    if let url = await ingestStore.loadPDFDocument(fileName: documentInfo.fileName) {
                        #if canImport(PDFKit)
                        pdfDocument = PDFDocument(url: url)
                        #endif
                    }
                    highlights = documentInfo.highlights
                    currentPage = documentInfo.lastReadPage
                }
            }
        }
    }

    // MARK: - PDF Content
    @ViewBuilder
    private var pdfContent: some View {
        #if canImport(PDFKit)
        if let pdfDoc = pdfDocument {
            PDFKitRepresentedView(
                document: pdfDoc,
                currentPage: $currentPage,
                onTextSelected: { selectedText = $0 }
            )
            .ignoresSafeArea()
        } else {
            ContentUnavailableView(L10n.Ingest.PDF.cannotLoadPDF, systemImage: DesignTokens.Icons.warning)
        }
        #else
        ContentUnavailableView(L10n.Ingest.PDF.notSupported, systemImage: DesignTokens.Icons.warning, description: Text(L10n.Ingest.PDF.notSupportedDesc))
        #endif
    }

    // MARK: - Bottom Bar
    private var bottomBar: some View {
        VStack(spacing: 0) {
            if showHighlightPanel && !selectedText.isEmpty {
                highlightEditor
            }

            HStack {
                #if canImport(PDFKit)
                Text("\(currentPage + 1) / \(pdfDocument?.pageCount ?? 0)")
                    .font(.caption)
                    .foregroundStyle(.appSecondary)
                #else
                Text(L10n.Ingest.PDF.pageZeroFormat)
                    .font(.caption)
                    .foregroundStyle(.appSecondary)
                #endif

                Spacer()

                if !highlights.isEmpty {
                    Button(action: { showHighlightPanel.toggle() }) {
                        Label("\(highlights.count)", systemImage: DesignTokens.Icons.highlighter)
                            .font(.caption)
                            .foregroundStyle(.appAccent)
                    }
                }
            }
            .padding(.horizontal, DesignTokens.Spacing.standardPadding)
            .padding(.vertical, DesignTokens.Spacing.small)
            .background(Color.appCard)
        }
    }

    // MARK: - Highlight Editor
    private var highlightEditor: some View {
        VStack(alignment: .leading, spacing: DesignTokens.Spacing.small) {
            Text(L10n.Ingest.PDF.annotateSelected)
                .font(.caption.weight(.semibold))
                .foregroundStyle(.appText)

            Text(selectedText)
                .font(.caption)
                .foregroundStyle(.appSecondary)
                .lineLimit(3)

            HStack(spacing: DesignTokens.Spacing.small) {
                ForEach(PDFHighlightColor.allRawValues, id: \.self) { color in
                    Button(action: { highlightColor = color }) {
                        Circle()
                            .fill(Color.pdfHighlight(color))
                            .frame(width: DesignTokens.IconSize.standard, height: DesignTokens.IconSize.standard)
                            .overlay(
                                Circle()
                                    .stroke(Color.appText, lineWidth: highlightColor == color ? DesignTokens.SystemStroke.selected : DesignTokens.SystemStroke.none)
                            )
                    }
                    // 自绘圆形色块需关闭 macOS 默认 bezel。
                    .buttonStyle(.plain)
                }
                Spacer()
            }

            TextField(L10n.Ingest.PDF.addNote, text: $highlightNote)
                .font(.caption)
        .roundedBorderTextFieldStyle()

            Button(action: saveHighlight) {
                Text(L10n.Ingest.PDF.saveAnnotation)
                    .font(.caption.weight(.semibold))
                    .foregroundStyle(.white)
                    .padding(.horizontal, DesignTokens.Spacing.medium)
                    .padding(.vertical, DesignTokens.Spacing.small)
                    .background(Color.appAccent)
                    .clipShape(RoundedRectangle(cornerRadius: DesignTokens.Spacing.smallRadius))
            }
            // 自绘圆角按钮需关闭 macOS 默认 bezel，避免双层外框。
            .buttonStyle(.plain)
        }
        .padding(DesignTokens.Spacing.medium)
        .background(Color.appCard)
    }

    // MARK: - Actions
    private func saveHighlight() {
        let highlight = PDFHighlight(
            pageIndex: currentPage,
            text: selectedText,
            color: highlightColor,
            note: highlightNote
        )
        highlights.append(highlight)

        Task {
            var docs = await ingestStore.loadPDFDocuments()
            if let index = docs.firstIndex(where: { $0.id == documentInfo.id }) {
                docs[index].highlights = highlights
                await ingestStore.savePDFDocuments(docs)
            }
        }

        selectedText = ""
        highlightNote = ""
        showHighlightPanel = false

        store.addLog(action: .highlight, target: documentInfo.title, details: L10n.Ingest.pdfPageNumber(currentPage + 1))
    }
}
