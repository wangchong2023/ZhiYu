//
//  SynthesisStore.swift
//  ZhiYu
//
//  Created by Antigravity on 2026/05/23.
//  Copyright © 2026 WangChong. All rights reserved.
//
//  系统层级：[L2] 业务功能层
//  核心职责：AI 合成实验室：摘要、思维导图、测验、报告生成。
//
import Foundation
import UFPCore
import Observation
import Combine
import Dependencies

@MainActor
@Observable
public final class SynthesisStore {
    @ObservationIgnored @Dependency(\.taskCenter) private var taskCenter
    public struct SynthesisDocument: Codable, Identifiable, Sendable {
        public let id: UUID
        public let type: SynthesisType
        public let name: String
        public let content: String
        public let createdAt: Date
        public let size: Int
        public var sourcePageIDs: [UUID]

        public init(id: UUID = UUID(), type: SynthesisType, name: String, content: String, createdAt: Date = Date(), size: Int, sourcePageIDs: [UUID] = []) {
            self.id = id
            self.type = type
            self.name = name
            self.content = content
            self.createdAt = createdAt
            self.size = size
            self.sourcePageIDs = sourcePageIDs
        }
    }

    public enum SynthesisType: String, CaseIterable, Codable, Identifiable, Sendable {
        case mindmap
        case slides
        case quiz
        case report
        case infographic
        case expansion
        public var id: String { rawValue }
        public var title: String {
            switch self {
            case .mindmap: return L10n.AI.Prompt.Expert.Mindmap.title
            case .slides: return L10n.AI.Prompt.Expert.Slides.title
            case .quiz: return L10n.AI.Prompt.Expert.Quiz.title
            case .report: return L10n.AI.Prompt.Expert.Report.title
            case .infographic: return L10n.Knowledge.Page.AI.infographic
            case .expansion: return L10n.Knowledge.Page.AI.expansion
            }
        }
        public var icon: String {
            switch self {
            case .mindmap: return "circle.hexagongrid.fill"
            case .slides: return "play.rectangle"
            case .quiz: return "checklist.checked"
            case .report: return "doc.text.magnifyingglass"
            case .infographic: return "chart.bar.doc.horizontal"
            case .expansion: return "text.badge.plus"
            }
        }
        public var formatIcon: String {
            switch self {
            case .mindmap: return "circle.hexagongrid.fill"
            case .slides: return "play.rectangle.fill"
            case .quiz: return "checklist.checked"
            case .report: return "doc.richtext.fill"
            case .infographic: return "chart.bar.fill"
            case .expansion: return "text.badge.plus"
            }
        }
        public var customPromptPlaceholder: String {
            switch self {
            case .mindmap: return L10n.AI.Synthesis.Control.Placeholder.mindmap
            case .slides: return L10n.AI.Synthesis.Control.Placeholder.slides
            case .quiz: return L10n.AI.Synthesis.Control.Placeholder.quiz
            case .report: return L10n.AI.Synthesis.Control.Placeholder.report
            case .infographic: return L10n.AI.Synthesis.Control.Placeholder.infographic
            case .expansion: return L10n.AI.Synthesis.Control.Placeholder.expansion
            }
        }
    }

    public enum SynthesisStatus: Equatable, Sendable {
        case idle
        case generating
        case completed
        case error(String)
        public var isError: Bool {
            if case .error = self { return true }
            return false
        }
    }

    @ObservationIgnored private var _synthesisResults: [SynthesisType: [SynthesisDocument]] = [:]
    public var synthesisResults: [SynthesisType: [SynthesisDocument]] {
        get { access(keyPath: \.synthesisResults); return _synthesisResults }
        set { withMutation(keyPath: \.synthesisResults) { _synthesisResults = newValue } }
    }

    @ObservationIgnored private var _synthesisStates: [SynthesisType: SynthesisStatus] = {
        var states: [SynthesisType: SynthesisStatus] = [:]
        for type in SynthesisType.allCases { states[type] = .idle }
        return states
    }()

    public var synthesisStates: [SynthesisType: SynthesisStatus] {
        get { access(keyPath: \.synthesisStates); return _synthesisStates }
        set { withMutation(keyPath: \.synthesisStates) { _synthesisStates = newValue } }
    }

    /// 预计算的聚合且排序后的所有合成文档列表（优化 UI 刷新性能）
    public var allSortedDocuments: [(SynthesisType, SynthesisDocument)] {
        SynthesisType.allCases.flatMap { type in
            (synthesisResults[type] ?? []).map { (type, $0) }
        }.sorted { $0.1.createdAt > $1.1.createdAt }
    }

    let maxSynthesisDocsPerType = 5

    /// 多 Vault 切换代次计数器（防止旧 Vault 异步合成结果落盘污染新 Vault 状态）
    @ObservationIgnored private var vaultGeneration: UInt64 = 0
    @ObservationIgnored private var cancellables = Set<AnyCancellable>()

    public init() {
        loadSynthesisResults()

        AppEventBus.shared.subscribeClearAllData { [weak self] in
            self?.clearAll()
        }.store(in: &cancellables)

        // 多 Vault 切换时重置进行中或报错的合成状态，避免旧笔记本状态串扰新笔记本
        NotificationCenter.default.publisher(for: .vaultWillSwitch)
            .sink { [weak self] _ in
                self?.resetTransientStatesForVaultSwitch()
            }
            .store(in: &cancellables)
    }

    /// 切换 Vault 时复位所有瞬态合成状态并推进代次（不抹除持久化文档）
    private func resetTransientStatesForVaultSwitch() {
        vaultGeneration &+= 1
        withMutation(keyPath: \.synthesisStates) {
            for type in SynthesisType.allCases {
                _synthesisStates[type] = .idle
            }
        }
    }

    /// 加载SynthesisResults
    /// 使用 resolveOptional 优雅降级：DI 容器未就绪时静默跳过，等待后续显式加载。
    public func loadSynthesisResults() {
        @Dependency(\.keyStore) var keyStore: (any KeyStoreProtocol)?
        guard let keyStore = keyStore else { return }
        for type in SynthesisType.allCases {
            let key = AppConstants.Keys.Storage.Legacy.synthesisDocsPrefix + type.rawValue
            if let data = keyStore.data(forKey: key),
               let docs = try? JSONDecoder().decode([SynthesisDocument].self, from: data) {
                _synthesisResults[type] = docs
            }
        }
    }

    /// 保存SynthesisResult
    /// - Parameter type: type
    /// - Parameter content: content
    /// 保存SynthesisResult
    /// - Parameter type: type
    /// - Parameter content: content
    @discardableResult
    public func saveSynthesisResult(type: SynthesisType, content: String, sourcePageIDs: [UUID] = []) -> SynthesisDocument? {
        let cleanedContent = Self.cleanMarkdown(content)
        let trimmed = cleanedContent.trimmingCharacters(in: .whitespacesAndNewlines)
        
        // 🛡️ 校验生成内容有效性：拒绝 0 字节、纯骨架关键字或小于最小字节阀值的无效填充
        guard !trimmed.isEmpty,
              trimmed != ProcessorConstants.MermaidSyntax.mindmap,
              trimmed != ProcessorConstants.MermaidSyntax.graphTD,
              trimmed != ProcessorConstants.MermaidSyntax.graph,
              trimmed.utf8.count >= AppConstants.ExportLimits.minValidSynthesisTextBytes else {
            Logger.shared.addLog(action: .ingest, target: type.title, details: "Synthesis result invalid or empty (size: \(trimmed.utf8.count) B)")
            return nil
        }

        let title = extractTitle(from: cleanedContent, type: type)
        let name = "\(title) - \(formatDateFull(Date()))"
        let size = cleanedContent.utf8.count
        let doc = SynthesisDocument(id: UUID(), type: type, name: name, content: cleanedContent, createdAt: Date(), size: size, sourcePageIDs: sourcePageIDs)

        var existing = synthesisResults[type] ?? []
        existing.insert(doc, at: 0)
        synthesisResults[type] = existing
        synthesisStates[type] = .completed
        persistResults(for: type)
        return doc
    }

    /// 核心分派执行不同类型的 AI 合成任务
    private func dispatchSynthesis(type: SynthesisType, content: String, sourceContent: String) async throws -> String {
        switch type {
        case .mindmap:
            return try await AISynthesisService.shared.generateMindMap(content: content, requireResult: true)
        case .slides:
            return try await AISynthesisService.shared.generatePresentation(content: content, fallbackSource: sourceContent, propagateErrors: true)
        case .quiz:
            return try await AISynthesisService.shared.generateQuiz(content: content, fallbackSource: sourceContent, propagateErrors: true)
        case .report:
            return try await AISynthesisService.shared.generateReport(content: content, fallbackSource: sourceContent, propagateErrors: true)
        case .infographic:
            return try await AISynthesisService.shared.generateInfographic(content: content, fallbackSource: sourceContent, propagateErrors: true)
        case .expansion:
            return try await AISynthesisService.shared.expandKnowledge(content: content, fallbackSource: sourceContent, propagateErrors: true)
        }
    }

    /// 执行Synthesis
    /// - Parameter type: type
    /// - Parameter combinedContent: combinedContent
    /// - Returns: 合成文档对象 SynthesisDocument
    public func performSynthesis(type: SynthesisType, combinedContent: String, options: SynthesisControlOptions = SynthesisControlOptions(), sourcePageIDs: [UUID] = []) async throws -> SynthesisDocument {
        guard synthesisStates[type] != SynthesisStatus.generating else { 
            throw AppError.synthesis("Task already in progress", code: -1)
        }

        let existingCount = synthesisResults[type]?.count ?? 0
        if existingCount >= maxSynthesisDocsPerType {
            // 容量管控：已达 5 份上限时拒绝生成并抛错，由 UI 层提示用户清理旧文档
            // 严禁自动删除用户历史文档（用户决策：抛错不删除）
            throw AppError.synthesis(L10n.AI.Synthesis.Error.limitReached, code: -2)
        }

        let capturedVaultGeneration = vaultGeneration
        withMutation(keyPath: \.synthesisStates) {
            _synthesisStates[type] = SynthesisStatus.generating
        }
        let taskID = taskCenter.addTask(type: .synthesis, name: type.title, target: L10n.Common.Sidebar.synthesis)

        let controlInstruction = options.promptInstruction

        // Prepend anti-hallucination + source citation + control options instruction
        let augmentedContent = """
        \(controlInstruction)

        \(L10n.AI.Synthesis.citationInstruction)

        ---
        \(combinedContent)
        """

        let traceID = UUID().uuidString
        Logger.shared.addLog(action: .ingest, target: type.title, details: "[TraceID: \(traceID)] Starting synthesis")

        do {
            let content = try await dispatchSynthesis(type: type, content: augmentedContent, sourceContent: combinedContent)
            guard vaultGeneration == capturedVaultGeneration else {
                taskCenter.failTask(id: taskID, error: L10n.AI.Synthesis.Error.invalidResult)
                throw CancellationError()
            }
            let strategy = SynthesisStrategyFactory.strategy(for: type)
            let processedContent = strategy.process(rawContent: content, sourceContent: combinedContent)
            
            let cleaned = Self.cleanMarkdown(processedContent).trimmingCharacters(in: .whitespacesAndNewlines)
            guard !cleaned.isEmpty, cleaned != ProcessorConstants.MermaidSyntax.mindmap, cleaned != ProcessorConstants.MermaidSyntax.graphTD, cleaned.utf8.count >= AppConstants.ExportLimits.minValidSynthesisTextBytes else {
                let invalidError = L10n.AI.Synthesis.Error.invalidResult
                Logger.shared.addLog(action: .ingest, target: type.title, details: "[TraceID: \(traceID)] Synthesis validation failed, invalid content")
                throw AppError.synthesis(invalidError, code: -3)
            }

            guard let savedDoc = self.saveSynthesisResult(type: type, content: processedContent, sourcePageIDs: sourcePageIDs) else {
                let invalidError = L10n.AI.Synthesis.Error.invalidResult
                throw AppError.synthesis(invalidError, code: -3)
            }
            Logger.shared.addLog(action: .ingest, target: type.title, details: "[TraceID: \(traceID)] [SynthesisStatus: Success] Saved doc \(savedDoc.id)")
            taskCenter.completeTask(id: taskID)
            return savedDoc
        } catch {
            Logger.shared.addLog(action: .ingest, target: type.title, details: "[TraceID: \(traceID)] [SynthesisStatus: Error] \(error.localizedDescription)")
            if vaultGeneration == capturedVaultGeneration {
                withMutation(keyPath: \.synthesisStates) {
                    self._synthesisStates[type] = SynthesisStatus.error(error.localizedDescription)
                }
            }
            taskCenter.failTask(id: taskID, error: error.localizedDescription)
            throw error
        }
    }

    /// 重命名SynthesisDoc（拦截纯空白名称并完整保留 sourcePageIDs 溯源引用）
    /// - Parameter type: type
    /// - Parameter docID: docID
    /// - Parameter newName: newName
    public func renameSynthesisDoc(type: SynthesisType, docID: UUID, newName: String) {
        let trimmedName = newName.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmedName.isEmpty,
              var docs = _synthesisResults[type],
              let idx = docs.firstIndex(where: { $0.id == docID }) else { return }
        let original = docs[idx]
        docs[idx] = SynthesisDocument(
            id: original.id,
            type: original.type,
            name: trimmedName,
            content: original.content,
            createdAt: original.createdAt,
            size: original.size,
            sourcePageIDs: original.sourcePageIDs
        )
        synthesisResults[type] = docs
        persistResults(for: type)
    }

    /// 删除SynthesisDoc
    /// - Parameter type: type
    /// - Parameter docID: docID
    public func deleteSynthesisDoc(type: SynthesisType, docID: UUID) {
        guard var docs = _synthesisResults[type] else { return }
        docs.removeAll { $0.id == docID }
        applyResultsUpdate(type: type, docs: docs)
    }

    /// batch删除SynthesisDocs
    /// - Parameter ids: ids
    public func batchDeleteSynthesisDocs(ids: Set<UUID>) {
        for type in SynthesisType.allCases {
            guard var docs = _synthesisResults[type], !docs.isEmpty else { continue }
            let originalCount = docs.count
            docs.removeAll { ids.contains($0.id) }
            if docs.count != originalCount {
                applyResultsUpdate(type: type, docs: docs)
            }
        }
    }

    /// 统一应用合成结果更新：写入 results、空则置 idle、持久化
    private func applyResultsUpdate(type: SynthesisType, docs: [SynthesisDocument]) {
        synthesisResults[type] = docs
        if docs.isEmpty {
            synthesisStates[type] = .idle
        }
        persistResults(for: type)
    }

    private enum ExportSanitizeConstants {
        static let unsafeTokens = ["..", "/", "\\", ":"]
        static let replacement = "-"
    }

    /// 清洗合成文档导出文件名：剥离控制字符/换行、替换路径穿越与分隔符并移除前导隐藏点号
    internal static func sanitizedExportFileName(from rawName: String, fallback: String) -> String {
        let disallowed = CharacterSet.controlCharacters.union(.newlines)
        let withoutControl = String(String.UnicodeScalarView(rawName.unicodeScalars.filter { !disallowed.contains($0) }))
        var trimmed = withoutControl.trimmingCharacters(in: .whitespacesAndNewlines)
        while trimmed.hasPrefix(SystemConstants.Character.dot) {
            trimmed.removeFirst()
        }
        var cleaned = ExportSanitizeConstants.unsafeTokens.reduce(trimmed) { partial, token in
            partial.replacingOccurrences(of: token, with: ExportSanitizeConstants.replacement)
        }
        while cleaned.hasPrefix(SystemConstants.Character.dot) {
            cleaned.removeFirst()
        }
        return cleaned.isEmpty ? fallback : cleaned
    }

    /// 导出SynthesisDocument
    /// - Parameter doc: doc
    /// - Returns: 链接
    public func exportSynthesisDocument(_ doc: SynthesisDocument) async throws -> URL {
        let fileName = Self.sanitizedExportFileName(from: doc.name, fallback: doc.type.rawValue)
        let url: URL
        switch doc.type {
        case .mindmap:
            url = try await WebViewExportService.shared.exportMindmapToPDF(mermaidCode: doc.content, fileName: fileName)
        case .slides:
            url = try await WebViewExportService.shared.exportToPPTX(markdown: doc.content, fileName: fileName)
        case .report, .quiz, .infographic, .expansion:
            url = try await WebViewExportService.shared.exportToPDF(markdown: doc.content, fileName: fileName)
        }

        let fileSize = (try? FileManager.default.attributesOfItem(atPath: url.path)[.size] as? Int64) ?? 0
        Logger.shared.addLog(
            action: .export,
            target: "\(doc.type.title): \(fileName)",
            details: "size:\(fileSize)"
        )

        return url
    }

    /// 清除All（同步递增 vaultGeneration，防止进行中异步合成任务完成后幽灵回写）
    public func clearAll() {
        vaultGeneration &+= 1
        withMutation(keyPath: \.synthesisResults) {
            _synthesisResults.removeAll()
        }
        withMutation(keyPath: \.synthesisStates) {
            for type in SynthesisType.allCases {
                _synthesisStates[type] = .idle
            }
        }
        
        for type in SynthesisType.allCases {
            removePersistedKey(for: type)
        }
    }

    /// 清理Markdown
    /// - Parameter text: text
    /// - Returns: 字符串
    static func cleanMarkdown(_ text: String) -> String {
        var cleaned = text
        // 注：原始 pattern 中 `\#` 在 Swift raw string `#"..."#` 中被解析为 `#`（转义），
        // 导致字符类中缺少 `#`，`\#` 无法被清理还原为 `#`。
        // 修复：直接在字符类中使用 `#`（字符类内 `#` 无需转义）。
        let pattern = #"\\([#\(\)\[\]\{\}\_\~\+\-\*\.\!\|])"#
        if let regex = try? NSRegularExpression(pattern: pattern, options: []) {
            let range = NSRange(location: 0, length: cleaned.utf16.count)
            cleaned = regex.stringByReplacingMatches(in: cleaned, options: [], range: range, withTemplate: FeatureConstants.RegexTemplate.captureGroup1)
        }
        cleaned = ChatContentSanitizer.restoreWikiLinkSyntax(in: cleaned)
        return cleaned.trimmingCharacters(in: .whitespacesAndNewlines)
    }

    private func extractTitle(from content: String, type: SynthesisType) -> String {
        if type == .quiz {
            let cleaned = content.trimmingCharacters(in: .whitespacesAndNewlines)
                .replacingOccurrences(of: SystemConstants.MarkdownSyntax.jsonCodeFence, with: "")
                .replacingOccurrences(of: SystemConstants.MarkdownSyntax.codeFence, with: "")
                .trimmingCharacters(in: .whitespacesAndNewlines)
            if let data = cleaned.data(using: .utf8),
               let json = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
               let title = json["title"] as? String {
                return title
            }
        }
        return SynthesisProcessor.extractTitle(from: content) ?? type.title
    }

    private func formatDateFull(_ date: Date) -> String {
        DateFormatterFactory.shared.string(from: date, dateStyle: .medium, timeStyle: .short)
    }
    
    private func persistResults(for type: SynthesisType) {
        let key = storageKey(for: type)
        @Dependency(\.keyStore) var keyStore: (any KeyStoreProtocol)?
        if let docs = _synthesisResults[type], !docs.isEmpty,
           let data = try? JSONEncoder().encode(docs) {
            keyStore?.set(data, forKey: key)
        } else {
            removePersistedKey(for: type)
        }
    }

    /// 统一移除指定类型的持久化键（Keychain + UserDefaults 双写清除）
    private func removePersistedKey(for type: SynthesisType) {
        let key = storageKey(for: type)
        @Dependency(\.keyStore) var keyStore: (any KeyStoreProtocol)?
        keyStore?.removeObject(forKey: key)
    }

    /// 构造合成文档的持久化存储键
    private func storageKey(for type: SynthesisType) -> String {
        AppConstants.Keys.Storage.Legacy.synthesisDocsPrefix + type.rawValue
    }
}

// MARK: - DependencyKey

public enum SynthesisStoreKey: DependencyKey {
    nonisolated public static var liveValue: SynthesisStore {
        runOnMainSync {
            ServiceContainer.shared.resolveOptional(SynthesisStore.self) ?? SynthesisStore()
        }
    }
    nonisolated public static var testValue: SynthesisStore { liveValue }
    nonisolated public static var previewValue: SynthesisStore { liveValue }
}

extension DependencyValues {
    nonisolated public var synthesisStore: SynthesisStore {
        get { self[SynthesisStoreKey.self] }
        set { self[SynthesisStoreKey.self] = newValue }
    }
}
