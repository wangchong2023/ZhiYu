//
//  IngestCoordinator.swift
//  ZhiYu
//
//  Created by Antigravity on 2026/05/23.
//  Copyright © 2026 WangChong. All rights reserved.
//
//  系统层级：[L2] 业务功能层
//  核心职责：Ingest 业务流 thin coordinator — 持有核心状态、DI 注入与表单编排逻辑，
//            将文件导入、URL 导入委托至专用扩展文件。
//
import SwiftUI
import UFPCore
import ZhiYuDomain
import Observation
import UniformTypeIdentifiers
import Dependencies

@MainActor
@Observable
final class IngestCoordinator {
    @ObservationIgnored @Dependency(\.toastService) var toastManager
    @ObservationIgnored @Dependency(\.taskCenter) var taskCenter
    // ── 基础设施依赖 ──
    @ObservationIgnored @Dependency(\.appStore) var store: AppStore
    @ObservationIgnored @Dependency(\.ingestStore) var ingestStore: IngestStore
    @ObservationIgnored @Dependency(\.llmService) var llmService: any LLMServiceProtocol
    @ObservationIgnored @Dependency(\.importRecordRepository) var importRecordRepo: any ImportRecordRepository
    @ObservationIgnored @Dependency(\.logger) private var logger: any LoggerProtocol

    // ── 频控 ──
    let importCooldownSeconds = AppConstants.Keys.ImportLimits.importCooldownSeconds
    var lastImportTime: Date = .distantPast

    /// 后台导入 Task 句柄，用于测试 tearDown 主动取消，避免跨测试状态污染
    private var ingestTask: Task<Void, Never>?

    // ── UI 控制状态 ──
    /// 异步任务状态真值源（统一承载 loading 与 failure，替代 isIngesting/errorMessage/showError 三件套）
    var status: AsyncStatus<Void> = .idle
    /// 是否正在导入（由 status 派生，兼容 View/测试读取）
    var isIngesting: Bool { status.isLoading }
    var isImporting: Bool {
        let elapsed = Date().timeIntervalSince(lastImportTime)
        return elapsed < importCooldownSeconds
    }
    var showManualForm = false
    var manualFormTitle = L10n.Ingest.manualEntry
    var showOCRScan = false
    var showURLImport = false
    var showFileImporter = false
    var showVoiceNote = false
    /// 当前错误消息（由 status.failure 派生，兼容 View/测试读取）
    var errorMessage: String? { status.errorMessage }
    /// 是否展示错误弹窗（由 status.failure 派生，提供 setter 供 alert 绑定关闭）
    var showError: Bool {
        get { status.errorMessage != nil }
        set {
            if !newValue, status.errorMessage != nil { status = .idle }
        }
    }
    var showLLMAlert = false

    // ── 业务表单数据 ──
    var newTitle = ""
    var newContent = ""
    var newType: PageType = .source
    var newCustomIcon: String?
    var newURL = ""
    var useSmartIngest = false
    var sourceHint: ImportCategory = .manual
    var pendingImageData: Data?
    var pendingVoiceFileURL: URL?
    /// Bug #66 修复：标记 VoiceNote/OCR 是否产生了新内容，供 sheet onDismiss 判断
    /// 是否应打开手动表单。避免依赖 newTitle.isEmpty 判断导致的状态泄漏误触发。
    var hasNewContent = false

    var isLLMConfigured: Bool {
        llmService.isReady
    }

    // ── 图片提取器（共享依赖） ──
    let imageExtractor = ImageExtractor()
    @ObservationIgnored @Dependency(\.importFileStore) var fileStore: any ImportFileStore

    init() {}

    // ── 业务动作 ──

    /// 导入冷却检查 — 消除 performIngest/handleFileImport/handleBatchURLImport 的重复 guard
    /// - Returns: `true` 表示冷却中（已弹提示），调用方应直接 return；`false` 表示可继续
    @discardableResult
    func checkImportCooldown() -> Bool {
        guard !isImporting else {
            toastManager.show(type: .info, message: L10n.Ingest.importCooldown)
            return true
        }
        return false
    }

    /// 执行导入摄取
    func performIngest() {
        if checkImportCooldown() { return }
        guard !useSmartIngest || isLLMConfigured else {
            showLLMAlert = true
            return
        }
        status = .loading(L10n.Common.loading)
        lastImportTime = Date()
        let recordID = UUID().uuidString

        guard let prep = prepareImportFiles(recordID: recordID) else {
            // prepareImportFiles 内部可能已设置 failure（如 OCR 超限），此处仅复位未设置错误的情形
            if status.errorMessage == nil { status = .idle }
            return
        }

        let title = newTitle
        let content = newContent
        let type = newType
        let icon = newCustomIcon
        let smart = useSmartIngest
        let category = sourceHint.rawValue

        let record = ImportRecord(
            id: recordID, category: category, title: title,
            status: ImportRecordStatus.processing, rawText: prep.rawText,
            sourceURL: nil, filePath: prep.savedPath,
            vaultID: VaultService.shared.selectedVaultID?.uuidString
        )
        Task { try? await importRecordRepo.save(record) }

        ingestTask = Task {
            do {
                let page = try await ingestStore.performIngest(
                    title: title,
                    content: content,
                    type: type,
                    tags: [],
                    customIcon: icon,
                    useSmart: smart,
                    useDeepScan: true
                )
                await markImportRecordDone(recordID: recordID, pageID: page.id)

                if let icon = icon {
                    var updated = page
                    updated.customIcon = icon
                    await store.updatePage(updated, forceDeepScan: true)
                }

                await MainActor.run {
                    self.status = .idle
                    self.showManualForm = false
                    self.resetForm()
                    HapticFeedback.shared.trigger(.success)
                }
            } catch {
                await markImportRecordFailed(recordID: recordID)
                await MainActor.run {
                    self.status = .failure(L10n.Ingest.importFailed)
                    HapticFeedback.shared.trigger(.error)
                }
            }
        }
    }

    /// 取消后台导入任务（用户离开页面或测试 tearDown 时调用）
    func cancelIngestTask() {
        ingestTask?.cancel()
        ingestTask = nil
    }

    /// 预备保存导入的多媒体及文本文件
    func prepareImportFiles(recordID: String) -> (savedPath: String?, rawText: String)? {
        let content = newContent
        let sourceName = sourceHint.displayName

        let rawText = "> \(L10n.Ingest.sourcePrefix)\(sourceName) | \(Date().formatted(date: .numeric, time: .shortened))\n\n\(content)"
        let textPath = fileStore.saveContent(rawText, category: sourceHint, ext: SystemConstants.FileExtension.markdown)

        if sourceHint == .ocr, let imgData = pendingImageData {
            if imgData.count > AppConstants.Keys.ImportLimits.maxOCRImageSizeBytes {
                // OCR 超限时仍保存 ImportRecord 标记为 failed，保留导入历史
                let failedRecord = ImportRecord(
                    id: recordID, category: sourceHint.rawValue, title: newTitle,
                    status: ImportRecordStatus.failed, rawText: rawText,
                    sourceURL: nil, filePath: textPath,
                    vaultID: VaultService.shared.selectedVaultID?.uuidString
                )
                Task { try? await importRecordRepo.save(failedRecord) }
                pendingImageData = nil
                status = .failure(L10n.Ingest.imageTooLarge)
                lastImportTime = .distantPast
                return nil
            }
            _ = fileStore.saveData(imgData, category: .ocr, ext: SystemConstants.FileExtension.jpg)
            pendingImageData = nil
        }

        return (textPath, rawText)
    }

    /// AI 标签与分类
    func triggerAITagging(for record: ImportRecord) {
        guard let rawText = record.rawText, !rawText.isEmpty,
              llmService.isReady else { return }
        let id = record.id
        Task {
            await MainActor.run {
                toastManager.show(type: .info, message: L10n.Ingest.aiTagging)
            }
            let snippet = String(rawText.prefix(AppConstants.Keys.ImportLimits.aiTagSnippetLength))
            let prompt = L10n.Ingest.aiTagPrompt(snippet)
            do {
                let result = try await llmService.chat(query: prompt, history: [], pages: [])
                let json = extractJSON(from: result.content)
                if let tags = json["tags"] as? [String], !tags.isEmpty {
                    try? await importRecordRepo.updateTags(id: id, tags: tags.joined(separator: ", "))
                } else if json["tags"] != nil {
                    logger.warning("[IngestCoordinator] AI 标签类型转换失败：\(String(describing: json["tags"]))")
                }
                if let alias = json["aliasTitle"] as? String, !alias.isEmpty {
                    if var r = try? await importRecordRepo.fetchByID(id) {
                        r.title = alias
                        try? await importRecordRepo.save(r)
                    }
                } else if json["aliasTitle"] != nil {
                    logger.warning("[IngestCoordinator] AI aliasTitle 类型转换失败：\(String(describing: json["aliasTitle"]))")
                }
                await MainActor.run {
                    toastManager.show(type: .success, message: L10n.Ingest.aiTagSuccess)
                }
            } catch {
                await MainActor.run {
                    toastManager.show(type: .error, message: L10n.Ingest.aiTagFailed)
                }
            }
        }
    }

    /// 从 LLM 返回文本中提取 JSON
    func extractJSON(from text: String) -> [String: Any] {
        JSONExtractor.extractJSONDictionary(from: text)
    }

    /// 重置Form
    func resetForm() {
        newTitle = ""
        newContent = ""
        newCustomIcon = nil
        useSmartIngest = false
    }

    // MARK: - 手工录入二次编辑

    /// 开启手工录入表单并预填已有的记录数据以供用户再次编辑与重新导入
    func openManualForm(with record: ImportRecord) {
        self.sourceHint = .manual
        self.manualFormTitle = L10n.Ingest.manualEntry
        self.newTitle = record.title

        let linkedPage: KnowledgePage? = {
            if let pageID = record.pageID, let uuid = UUID(uuidString: pageID),
               let matched = store.pages.first(where: { $0.id == uuid }) {
                return matched
            }
            return store.pages.first(where: { $0.title == record.title })
        }()

        self.newContent = resolveManualEditContent(for: record, linkedPage: linkedPage)

        if let page = linkedPage {
            self.newType = page.pageType
            self.newCustomIcon = page.customIcon
        } else {
            self.newType = .source
            self.newCustomIcon = nil
        }

        self.showManualForm = true
    }

    /// 依次从 rawText、本地磁盘文件、关联 KnowledgePage 正文回退解析手工记录的可编辑内容
    private func resolveManualEditContent(for record: ImportRecord, linkedPage: KnowledgePage?) -> String {
        if let raw = record.rawText, !raw.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
            let lines = raw.components(separatedBy: .newlines)
            if let firstLine = lines.first,
               firstLine.hasPrefix(">"),
               lines.count > AppConstants.Keys.ImportLimits.manualFormHeaderSkipLines {
                let stripped = lines
                    .dropFirst(AppConstants.Keys.ImportLimits.manualFormHeaderSkipLines)
                    .joined(separator: "\n")
                    .trimmingCharacters(in: .whitespacesAndNewlines)
                if !stripped.isEmpty { return stripped }
            }
            return raw
        }

        if let path = record.filePath,
           let diskText = try? String(contentsOfFile: path, encoding: .utf8),
           !diskText.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
            return diskText
        }

        if let pageContent = linkedPage?.content,
           !pageContent.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
            return pageContent
        }

        return ""
    }

    /// 标记导入记录为完成状态并关联页面 ID，消除多处重复的 updateStatus + updatePageID 调用
    func markImportRecordDone(recordID: String, pageID: UUID) async {
        try? await importRecordRepo.updateStatus(id: recordID, status: ImportRecordStatus.done, completedAt: Date())
        try? await importRecordRepo.updatePageID(id: recordID, pageID: pageID.uuidString)
    }

    /// 标记导入记录为失败状态，消除多处重复的 updateStatus(.failed) 调用
    func markImportRecordFailed(recordID: String) async {
        try? await importRecordRepo.updateStatus(id: recordID, status: ImportRecordStatus.failed, completedAt: Date())
    }
}
