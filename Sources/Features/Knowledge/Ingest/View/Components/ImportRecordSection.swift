//
//  ImportRecordSection.swift
//  ZhiYu
//
//  Created by Antigravity on 2026/06/10.
//  Copyright © 2026 WangChong. All rights reserved.
//
//  系统层级：[L3] 表现层
//  核心职责：导入原始内容分段 Tab + 卡片列表区域

import SwiftUI
import UFPCore
import QuickLook
import Dependencies
import UFPDesignSystem
#if canImport(PDFKit)
import PDFKit
#endif

/// 预览用临时产物目录名（系统可随时清理，不落用户可见文档目录）
private enum PreviewArtifactConstants {
    static let directoryName = "PreviewArtifacts"
}

/// 校验是否是纯文本文件后缀（消除 ImportRecordSection 与 ImportPreviewHandler 的重复定义）
private func isTextFile(path: String) -> Bool {
    let ext = URL(fileURLWithPath: path).pathExtension.lowercased()
    return SystemConstants.FileExtension.textFileExtensions.contains(ext)
}

/// macOS 双栏工作台右侧即时预览载荷
struct InlineImportPreview: Equatable {
    let record: ImportRecord
    let pdfURL: URL?
    let text: String?
    let filePath: String?

    static func == (lhs: InlineImportPreview, rhs: InlineImportPreview) -> Bool {
        lhs.record.id == rhs.record.id && lhs.pdfURL == rhs.pdfURL && lhs.filePath == rhs.filePath && lhs.text == rhs.text
    }
}

struct ImportRecordSection: View {
    @State private var selectedCategory: String = FeatureConstants.CategoryFilter.all
    @State private var records: [ImportRecord] = []
    @State private var previewText: String?
    @State private var previewFilePath: String?
    @State private var previewPDFURL: URL?
    @State private var previewRecord: ImportRecord?
    @State private var showTextPreview = false
    @State private var quickLookURL: URL?
    @Environment(Router.self) var router
    var onAITag: ((ImportRecord) -> Void)?
    var onManualEdit: ((ImportRecord) -> Void)?
    /// macOS 双栏模式下的右侧即时预览回调（传入时点击记录优先在右侧面板实时预览，不强弹 Sheet）
    var onSelectInlinePreview: ((InlineImportPreview) -> Void)?
    /// 当导入记录未持久化 rawText 时，按关联 pageID 回退读取知识页面正文用于内联预览
    var resolvePageContent: ((UUID) -> String?)?

    @Dependency(\.importRecordRepository) private var repo: any ImportRecordRepository
    @Dependency(\.urlOpener) private var urlOpener: any URLOpenerProtocol
    @Dependency(\.shareSheet) private var shareSheet: any ShareSheetProtocol

    private let tabs: [(key: String, label: String)] = {
        var items: [(String, String)] = [(FeatureConstants.CategoryFilter.all, L10n.Ingest.importAll)]
        for cat in ImportCategory.allCases {
            items.append((cat.rawValue, cat.displayName))
        }
        return items
    }()

    var body: some View {
        VStack(alignment: .leading, spacing: DesignTokens.Spacing.medium) {
            AppSectionHeader(title: L10n.Ingest.importRecords, icon: "arrow.down.doc")

            ScrollView(.horizontal, showsIndicators: false) {
                HStack(spacing: DesignTokens.Spacing.small) {
                    ForEach(tabs, id: \.key) { tab in
                        categoryTab(tab.key, tab.label)
                    }
                }
            }

            if records.isEmpty {
                Text(L10n.Ingest.noImportRecords)
                    .font(.subheadline)
                    .foregroundStyle(.secondary)
                    .padding(.vertical, DesignTokens.Spacing.large)
                    .frame(maxWidth: .infinity)
            } else if selectedCategory == FeatureConstants.CategoryFilter.all {
                tagGroupedList
            } else {
                flatCardList(records)
            }
        }
        .appAdaptiveSheet(isPresented: $showTextPreview, preset: .large) {
            textPreviewSheetContent
        }
        .quickLookPreview($quickLookURL)
        .task { await loadRecords() }
        .onChange(of: selectedCategory) { _, _ in Task { await loadRecords() } }
    }
    
    @ViewBuilder
    private var textPreviewSheetContent: some View {
        AppSheetContainer(
            title: previewRecord?.title ?? L10n.Ingest.rawContentTitle,
            mode: .inspector { showTextPreview = false }
        ) {
            Group {
                #if canImport(PDFKit)
                if let pdfURL = previewPDFURL {
                    PDFPreviewWrapper(url: pdfURL)
                        .frame(maxWidth: .infinity, maxHeight: .infinity)
                } else if previewRecord?.category == FeatureConstants.SourceType.ocr {
                    ocrFullPreviewView
                } else {
                    standardPreviewScrollView
                }
                #else
                if previewRecord?.category == FeatureConstants.SourceType.ocr {
                    ocrFullPreviewView
                } else {
                    standardPreviewScrollView
                }
                #endif
            }
        }
    }

    @ViewBuilder
    private var ocrFullPreviewView: some View {
        VStack(spacing: 0) {
            ocrPreviewHeader
        }
        .padding(DesignTokens.Spacing.small)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }

    @ViewBuilder
    private var standardPreviewScrollView: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: DesignTokens.Spacing.medium) {
                if previewRecord?.category == FeatureConstants.SourceType.voice {
                    VoiceAudioPlayerView(
                        title: previewRecord?.title ?? "",
                        audioPath: previewFilePath,
                        transcribedText: previewText ?? ""
                    )
                } else {
                    HStack {
                        previewSourceBadge
                        Spacer()
                    }
                }
                
                if previewRecord?.category != FeatureConstants.SourceType.voice {
                    if let text = previewText, !text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
                        FormattedMarkdownText(text: cleanPreviewText(text))
                            .padding(.top, DesignTokens.Spacing.tiny)
                    } else if let path = previewFilePath {
                        FileTextPreviewView(filePath: path)
                    }
                }
            }
            .padding()
        }
    }
    
    private func cleanPreviewText(_ text: String) -> String {
        WikiLinkTextSanitizer.convertToQuoted(text)
    }

    // MARK: - 预览分发

    private func previewContent(_ record: ImportRecord, forceRaw: Bool = false) {
        previewRecord = record
        
        #if canImport(UIKit)
        // 仅当文件确实是 PDF（扩展名是 .pdf 或 category 为 pdf）时才进行 PDF 构建与 QuickLook 弹窗
        let titleLower = record.title.lowercased()
        let catLower = record.category.lowercased()
        let isPDF = catLower == SystemConstants.FileExtension.pdf || titleLower.hasSuffix(".\(SystemConstants.FileExtension.pdf)") || record.filePath?.lowercased().hasSuffix(".\(SystemConstants.FileExtension.pdf)") == true

        // 对于 OCR 扫描分类，强制走智宇原生带有手势捏合与缩放控制按钮的 ZoomableOCRImageView 预览弹窗
        if catLower == FeatureConstants.SourceType.ocr {
            previewText = record.rawText ?? record.title
            previewFilePath = record.filePath
            showTextPreview = true
            return
        }

        if isPDF {
            let previewDirectory = ApplicationStorageLocation.temporaryDirectory(
                named: PreviewArtifactConstants.directoryName
            )
            let pdfFileName = (record.filePath as NSString?)?.lastPathComponent ?? "\(record.id).pdf"
            let targetPath = previewDirectory.appendingPathComponent(pdfFileName).path
            
            if let pdfURL = DemoPDFBuilder.ensurePDFExists(at: targetPath, title: record.title, content: record.rawText ?? record.title) {
                quickLookURL = pdfURL
                return
            }
        }
        #endif

        let handler = ImportPreviewHandler(urlOpener: urlOpener, shareSheet: shareSheet, router: router)
        let preferInline = !forceRaw && onSelectInlinePreview != nil
        // macOS 双栏内联预览模式下，点击卡片（含手动输入记录）一律优先右侧直接预览，避免误弹编辑窗；编辑走右键菜单
        let action = handler.resolveAction(for: record, forceRaw: forceRaw || preferInline)
        applyPreviewAction(action, record: record, preferInline: preferInline)
    }

    private func applyPreviewAction(_ action: PreviewAction, record: ImportRecord, preferInline: Bool) {
        switch action {
        case .navigateToPage(let uuid):
            if preferInline,
               let pageText = resolvePageContent?(uuid),
               !pageText.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
                deliverPreview(record: record, pdfURL: nil, text: pageText, filePath: nil, preferInline: true)
            } else {
                router.navigateToPage(id: uuid)
            }
        case .manualEdit:
            onManualEdit?(record)
        case .localTextFile(let path):
            let diskContent = try? String(contentsOfFile: path, encoding: .utf8)
            let resolvedText = (diskContent?.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty == false)
                ? diskContent
                : record.rawText
            deliverPreview(record: record, pdfURL: nil, text: resolvedText, filePath: path, preferInline: preferInline)
        case .localBinaryFile(let url):
            presentLocalBinary(url, record: record, preferInline: preferInline)
        case .openURL(let url):
            Task { await urlOpener.open(url) }
        case .rawTextPreview(let text):
            deliverPreview(record: record, pdfURL: nil, text: text, filePath: nil, preferInline: preferInline)
        case .none:
            break
        }
    }

    private func presentLocalBinary(_ url: URL, record: ImportRecord, preferInline: Bool) {
        let ext = url.pathExtension.lowercased()
        #if canImport(PDFKit)
        if ext == SystemConstants.FileExtension.pdf {
            if PDFKit.PDFDocument(url: url) != nil {
                deliverPreview(record: record, pdfURL: url, text: nil, filePath: url.path, preferInline: preferInline)
            } else {
                // Demo 模拟或非二进制 PDF 文件回退为文本/Markdown 渲染，避免 PDFView 黑屏
                let diskContent = try? String(contentsOf: url, encoding: .utf8)
                let fallbackText = (diskContent?.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty == false)
                    ? diskContent
                    : record.rawText
                deliverPreview(record: record, pdfURL: nil, text: fallbackText, filePath: url.path, preferInline: preferInline)
            }
            return
        }
        #endif
        if record.category == FeatureConstants.SourceType.ocr || ["png", "jpg", "jpeg", "heic", "webp"].contains(ext) {
            let resolvedPath = refreshBundledDemoOCRIfNeeded(at: url, record: record)
            deliverPreview(record: record, pdfURL: nil, text: record.rawText, filePath: resolvedPath, preferInline: preferInline)
            return
        }
        quickLookURL = url
    }

    private enum DemoOCRResource {
        static let folderScan = "ocr_folder_scan"
        static let storeManual = "ocr_store_manual"
        static let pngExtension = "png"
    }

    /// 若沙盒中存有旧版乱码 Demo OCR 图片，优先从 Bundle 同步最新高清原图
    private func refreshBundledDemoOCRIfNeeded(at url: URL, record: ImportRecord) -> String {
        let name = url.lastPathComponent
        let bundleResource: String? = if record.title == L10n.InitialNotebook.PKM.title2 || name.contains(DemoOCRResource.folderScan) {
            DemoOCRResource.folderScan
        } else if record.title == L10n.InitialNotebook.Coffee.title2 || name.contains(DemoOCRResource.storeManual) {
            DemoOCRResource.storeManual
        } else {
            nil
        }
        if let res = bundleResource, let bundleURL = Bundle.main.url(forResource: res, withExtension: DemoOCRResource.pngExtension) {
            return bundleURL.path
        }
        return url.path
    }

    private func deliverPreview(
        record: ImportRecord,
        pdfURL: URL?,
        text: String?,
        filePath: String?,
        preferInline: Bool
    ) {
        if preferInline, let onSelectInlinePreview {
            onSelectInlinePreview(InlineImportPreview(record: record, pdfURL: pdfURL, text: text, filePath: filePath))
        } else {
            previewPDFURL = pdfURL
            previewText = text
            previewFilePath = filePath
            showTextPreview = true
        }
    }

    // MARK: - 动态来源 Badge 胶囊与 Markdown 格式化渲染

    @ViewBuilder
    private var ocrPreviewHeader: some View {
        if let record = previewRecord {
            VStack(alignment: .leading, spacing: DesignTokens.Spacing.small) {
                HStack {
                    sourceBadge(
                        label: L10n.Ingest.ocrScan,
                        icon: DesignTokens.Icons.cameraViewfinder,
                        color: .appAccent
                    )

                    Spacer()

                    Text(L10n.Ingest.imageOCRLabel)
                        .font(.caption2.monospacedDigit())
                        .foregroundStyle(.secondary)
                }
                
                #if canImport(UIKit)
                let previewDirectory = ApplicationStorageLocation.temporaryDirectory(
                    named: PreviewArtifactConstants.directoryName
                )
                let imgPath = (record.filePath as NSString?)?.lastPathComponent ?? "\(record.id).png"
                let targetPath = previewDirectory.appendingPathComponent(imgPath).path
                
                if let uiImg = DemoImageBuilder.ensureImageExists(at: targetPath, title: record.title) {
                    ZoomableOCRImageView(image: uiImg)
                        .frame(maxWidth: .infinity, maxHeight: .infinity)
                        .padding(.vertical, DesignTokens.Spacing.tiny)
                }
                #endif
            }
        }
    }

    @ViewBuilder
    private var previewSourceBadge: some View {
        let cat = previewRecord?.category ?? FeatureConstants.SourceType.file
        let badge = badgeAttributes(for: cat)
        sourceBadge(
            label: badge.label,
            icon: badge.icon,
            color: badge.color
        )
    }

    /// 来源 Badge 胶囊，消除 ocrPreviewHeader 与 previewSourceBadge 的重复修饰符链
    @ViewBuilder
    private func sourceBadge(label: String, icon: String, color: Color) -> some View {
        SourceBadge(label: label, icon: icon, color: color)
    }

    /// Badge 属性结构体，承载 category 对应的 label/icon/color
    private struct BadgeAttributes {
        let label: String
        let icon: String
        let color: Color
    }

    /// 一次性返回 category 对应的 label/icon/color，消除三个独立 switch 的重复 case 分支
    private func badgeAttributes(for category: String) -> BadgeAttributes {
        switch category {
        case FeatureConstants.SourceType.ocr: return BadgeAttributes(label: L10n.Ingest.ocrScan, icon: "camera.viewfinder", color: Color.theme.purple)
        case FeatureConstants.SourceType.voice: return BadgeAttributes(label: L10n.Ingest.voiceNote, icon: "waveform", color: Color.theme.pink)
        case FeatureConstants.SourceType.link: return BadgeAttributes(label: L10n.Ingest.urlImport, icon: "link", color: Color.theme.blue)
        case FeatureConstants.SourceType.manual: return BadgeAttributes(label: L10n.Ingest.manualEntry, icon: "square.and.pencil", color: Color.theme.orange)
        default: return BadgeAttributes(label: L10n.Ingest.fileImport, icon: "doc.text", color: .appAccent)
        }
    }

    // MARK: - 标签分组（仅在"全部"tab）

    private var tagGroupedList: some View {
        let grouped = ImportRecordTagGrouper.group(records, untaggedLabel: L10n.Ingest.untagged)
        return VStack(spacing: DesignTokens.Spacing.small) {
            ForEach(grouped.keys.sorted(), id: \.self) { tag in
                VStack(alignment: .leading, spacing: DesignTokens.Spacing.tightPadding) {
                    Text(tag)
                        .font(.caption.weight(.semibold))
                        .foregroundStyle(.appAccent)
                        .padding(.horizontal, DesignTokens.Spacing.tiny)
                    flatCardList(grouped[tag] ?? [], groupTag: tag)
                }
            }
        }
    }

    // MARK: - 平铺列表

    /// 包装结构体，为 SwiftUI 提供结合 tag 分组的联合唯一 ID，避免 ID 重复导致手势分发失效
    fileprivate struct GroupedRecord: Identifiable {
        let record: ImportRecord
        let tag: String
        var id: String { "\(tag)-\(record.id)" }
    }

    /// 平铺渲染卡片列表
    /// - Parameters:
    ///   - items: 待显示的导入记录数组
    ///   - groupTag: 当前的分组标签，用于防止重复 ID
    private func flatCardList(_ items: [ImportRecord], groupTag: String = "") -> some View {
        let groupedItems = items.map { GroupedRecord(record: $0, tag: groupTag) }
        return ForEach(groupedItems) { wrapper in
            let record = wrapper.record
            ImportRecordCard(
                record: record,
                onTap: { previewContent(record) },
                onPreview: { previewContent(record, forceRaw: true) },
                onOpenWith: {
                    guard let path = record.filePath else { return }
                    let fileURL = URL(fileURLWithPath: path)
                    Task { await shareSheet.presentShareSheet(items: [fileURL]) }
                },
                onEdit: {
                    if onSelectInlinePreview != nil {
                        previewContent(record)
                    }
                    onManualEdit?(record)
                }
            )
        }
    }

    private func categoryTab(_ key: String, _ label: String) -> some View {
        let selected = selectedCategory == key
        return Button(action: { selectedCategory = key }) {
            Text(label)
                .font(.caption.weight(selected ? .semibold : .regular))
                .padding(.horizontal, DesignTokens.Spacing.medium)
                .padding(.vertical, DesignTokens.Spacing.tightPadding)
                .background(selected ? Capsule().fill(Color.appAccent) : Capsule().fill(Color.appCard))
                .foregroundStyle(selected ? .white : .secondary)
        }
    }

    private func loadRecords() async {
        let cat: String? = selectedCategory == FeatureConstants.CategoryFilter.all ? nil : selectedCategory
        let defaultFetchLimit = 50
        let fetched = (try? await repo.fetchAll(category: cat, limit: defaultFetchLimit)) ?? []
        records = fetched.map { sanitizeRecordSize($0) }
        selectInitialInlinePreviewIfNeeded()
    }

    /// macOS 双栏首次加载时静默选中首条可内联预览的记录（绝不触发弹窗或外部跳转）
    private func selectInitialInlinePreviewIfNeeded() {
        guard onSelectInlinePreview != nil, previewRecord == nil else { return }
        let handler = ImportPreviewHandler(urlOpener: urlOpener, shareSheet: shareSheet, router: router)
        for candidate in records {
            let action = handler.resolveAction(for: candidate, forceRaw: true)
            switch action {
            case .localTextFile, .localBinaryFile, .rawTextPreview:
                previewRecord = candidate
                applyPreviewAction(action, record: candidate, preferInline: true)
                return
            default:
                continue
            }
        }
    }

    /// 对旧有 Demo 数据库残留小字节记录进行实时自愈与计算修愈
    private func sanitizeRecordSize(_ record: ImportRecord) -> ImportRecord {
        var rec = record
        let title = record.title
        
        let demoSnippetMap: [String: String] = [
            L10n.InitialNotebook.PKM.title1: L10n.InitialNotebook.Snippet.methodology,
            L10n.InitialNotebook.PKM.title4: L10n.InitialNotebook.Snippet.pkmVoiceForget,
            L10n.InitialNotebook.PKM.title5: L10n.InitialNotebook.Snippet.pkmRagLink,
            L10n.InitialNotebook.PKM.title2: L10n.InitialNotebook.Snippet.pkmOcrFolder,
            L10n.InitialNotebook.Coffee.title1: L10n.InitialNotebook.Snippet.luckin,
            L10n.InitialNotebook.Coffee.title2: L10n.InitialNotebook.Snippet.coffeeOcrManual,
            L10n.InitialNotebook.Coffee.title4: L10n.InitialNotebook.Snippet.coffeeVoiceProcure,
            L10n.InitialNotebook.Coffee.title5: L10n.InitialNotebook.Snippet.survey
        ]
        
        if let snippet = demoSnippetMap[title] {
            let size = Int64(snippet.utf8.count)
            if (rec.fileSize ?? 0) < size {
                rec.fileSize = size
                rec.rawText = snippet
            }
        }
        return rec
    }
}

// MARK: - 预览动作分发处理器（支持单元测试）

enum PreviewAction: Equatable {
    case navigateToPage(id: UUID)
    case manualEdit
    case localTextFile(path: String)
    case localBinaryFile(url: URL)
    case openURL(url: URL)
    case rawTextPreview(text: String)
    case none
}

struct ImportPreviewHandler {
    let urlOpener: any URLOpenerProtocol
    let shareSheet: any ShareSheetProtocol
    let router: Router
    
    /// 根据导入记录的状态和内容，决定预览分发动作
    func resolveAction(for record: ImportRecord, forceRaw: Bool = false) -> PreviewAction {
        // 1. 对于用户手工输入的记录，优先分派编辑事件以拉起输入编辑表单
        if !forceRaw, record.category == ImportCategory.manual.rawValue {
            return .manualEdit
        }

        // 2. 本地磁盘文件校验（自动进行相对路径/绝对路径寻址补全与自愈）
        if let path = resolveExistingFilePath(record.filePath) {
            if isTextFile(path: path) {
                return .localTextFile(path: path)
            }
            return .localBinaryFile(url: URL(fileURLWithPath: path))
        }
        
        // 3. 原始文本预览（支持 OCR 扫描文本、语音转文字速记、网页抓取文本弹窗预览）
        if let rawText = record.rawText, !rawText.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
            return .rawTextPreview(text: rawText)
        }

        // 4. 网页链接 → 默认浏览器 / Web Preview 打开
        if let urlStr = record.sourceURL, let url = URL(string: urlStr) {
            return .openURL(url: url)
        }

        // 5. 若无原始文本/文件，则降级跳转至已合成的知识页面
        if let pageID = record.pageID, let uuid = UUID(uuidString: pageID) {
            return .navigateToPage(id: uuid)
        }
        
        return .none
    }
    
    /// 自愈补全相对路径或校验物理存在的沙盒绝对路径
    private func resolveExistingFilePath(_ rawPath: String?) -> String? {
        guard let path = rawPath, !path.isEmpty else { return nil }
        
        // A. 原始绝对路径存在
        if FileManager.default.fileExists(atPath: path) {
            return path
        }
        
        // B. 路径自愈：依次在应用私有目录与旧版 Documents 目录中查找同名文件
        let fileName = (path as NSString).lastPathComponent
        let candidateRoots = [
            ApplicationStorageLocation.applicationSupport,
            ApplicationStorageLocation.legacyDocumentsRoot
        ]
        for root in candidateRoots {
            let resolvedURL = root.appendingPathComponent(fileName)
            if FileManager.default.fileExists(atPath: resolvedURL.path) {
                return resolvedURL.path
            }
        }
        
        return nil
    }
}
