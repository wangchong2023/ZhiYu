//
//  IngestService.swift
//  ZhiYu
//
//  Created by Antigravity on 2026/05/23.
//  Copyright © 2026 WangChong. All rights reserved.
//
//  系统层级：[L2] 业务功能层
//  核心职责：实现 Ingest 模块的核心业务逻辑服务。
//
import Foundation
import UFPCore
import Compression
import Dependencies

// MARK: - Ingest Service (Knowledge Ingestion)
actor IngestService: IngestServiceProtocol {
    @Dependency(\.documentExtractionService) private var docExtractor: any DocumentExtractionServiceProtocol
    @Dependency(\.databaseManager) private var dbManager: DatabaseManager
    @ObservationIgnored @Dependency(\.taskCenter) private var taskCenter
    let scraper: WebScraperProcessor

    /// 初始化 IngestService
    /// - Parameter scraper: 网页抓取处理器。默认构建生产抓取链；测试可注入带 Mock 责任链的实例。
    init(scraper: WebScraperProcessor = WebScraperProcessor()) {
        self.scraper = scraper
    }

    /// 将原始内容摄入知识库：执行安全脱敏、进行 RAG 分块与向量索引、自动抽取并链接已知页面概念。
    /// - Parameters:
    ///   - title: 知识页面的标题
    ///   - content: 待处理的原始文档内容
    ///   - type: 创建的知识页面类型，默认为来源页面
    ///   - sourceURL: 文档外链或网页地址 (可选)
    ///   - rawSnippet: 原始文本的快照片段 (可选)
    ///   - forceDeepScan: 是否强制拉起 AI 执行深度语义索引
    ///   - llmService: 用于解析的 AI 大模型服务 (可选)
    ///   - pageStore: 底层数据存储仓储
    ///   - fileSize: 原始文件大小 (字节，可选)
    ///   - sourceType: 文件物理类型后缀 (可选)
    /// - Returns: 封装、链接完成并安全持久化后的知识页面对象
    func ingestRawContent(
        title: String,
        content: String,
        type: PageType = .source,
        sourceURL: String? = nil,
        rawSnippet: String? = nil,
        forceDeepScan: Bool = false,
        llmService: (any LLMServiceProtocol)? = nil,
        pageStore: any AnyPageStore,
        fileSize: Int64? = nil,
        sourceType: String? = nil
    ) async throws -> KnowledgePage {
        try Task.checkCancellation()
        let startTime = Date()
        let manager = dbManager  // 捕获以跨 actor 边界传递
        // Finding #18 修复：通过 TransactionGatekeeper 获取事务许可，排空期间抛 draining
        try await manager.incrementActiveTransactions()

        // Bug #120 & #336 修复：所有退出路径严格精确释放一次事务许可（不在 throw 前重复 decrement）
        do {
            let pageID = UUID()

            // 1. 内容脱敏（深度扫描的 RAG 分块/向量索引在页面落库后执行，见步骤 3）
            let sanitized = PromptSanitizer.shared.sanitize(content)

            // 2. 创建包含归档信息的原始页面
            // Bug #136 修复：anyCreatePage 失败时返回 nil，由统一 catch 释放事务许可，避免双重 decrement
            // 审计 P0-1 修复：pageID 必须贯穿到存储层——否则分块以孤儿 id 落库
            // （外键约束失败或永久孤儿），LLMContextBuilder 按 chunk.pageID 检索必然 miss
            guard let rawPage = await pageStore.anyCreatePage(
                pageID: pageID,
                title: title,
                pageType: type,
                customIcon: nil,
                content: sanitized,
                tags: ["ingested"],
                sourceURL: sourceURL,
                rawSnippet: rawSnippet ?? String(sanitized.prefix(FeatureConstants.IngestLimit.rawSnippetLength)),
                fileSize: fileSize,
                sourceType: sourceType,
                forceDeepScan: forceDeepScan
            ) else {
                throw AppError.ingest(L10n.Ingest.error)
            }

            // 3. 审计 P0-1 关键时序修复：RAG 分块/向量索引必须在页面行落库之后执行——
            // page_chunks.page_id 外键约束 knowledge_pages.id（PRAGMA foreign_keys=ON 恒启用），
            // 页面行不存在时插入分块必然失败（SQLite error 19），导致分块静默丢失、
            // 分块 pageID 与真实页面 id 契约断裂。分块以 rawPage.id（Upsert 后真实持久化 id）索引。
            let processedContent = await performRAGIngestion(
                rawPage: rawPage,
                sanitized: sanitized,
                pageID: rawPage.id,
                forceDeepScan: forceDeepScan,
                llmService: llmService,
                pageStore: pageStore
            )

            // 4. 自动识别并关联双链概念
            let page = await applyConceptLinks(
                rawPage: rawPage,
                processedContent: processedContent,
                pageStore: pageStore,
                forceDeepScan: forceDeepScan
            )

            let duration = Date().timeIntervalSince(startTime)
            pageStore.addLog(
                action: .create,
                target: title,
                details: "Ingested \(processedContent.count) chars. DeepScan: \(forceDeepScan)",
                duration: duration,
                startTime: startTime,
                endTime: Date(),
                module: FeatureConstants.ModuleName.ingestService
            )

            await manager.decrementActiveTransactions()
            return page
        } catch {
            await manager.decrementActiveTransactions()
            throw error
        }
    }

    /// 执行 RAG 摄入管道：语义增强 → 父子分块 → 向量索引（必须在页面行落库后调用）。
    /// - Parameters:
    ///   - rawPage: 已持久化页面（content 为落库后状态，Upsert 复用 id）
    ///   - sanitized: 已脱敏的原始内容
    ///   - pageID: 已持久化页面的真实 id（Upsert 后），分块外键约束该 id
    ///   - forceDeepScan: 是否强制深度扫描
    ///   - llmService: AI 接口模型
    ///   - pageStore: 数据存储
    /// - Returns: 管道增强后的正文（未启用管道或失败时返回原始内容）
    private func performRAGIngestion(
        rawPage: KnowledgePage,
        sanitized: String,
        pageID: UUID,
        forceDeepScan: Bool,
        llmService: (any LLMServiceProtocol)?,
        pageStore: any AnyPageStore
    ) async -> String {
        guard forceDeepScan || llmService != nil else { return sanitized }
        guard let vectorStore = pageStore as? any VectorIndexableStore else { return sanitized }

        let provider = await MainActor.run { vectorStore.embeddingProvider }
        do {
            let enriched = try await KnowledgeIngestPipeline.shared.process(
                content: sanitized,
                pageID: pageID,
                llm: llmService,
                embeddingProvider: provider
            )
            // 深度扫描可能改变正文（语义增强/链接注入），若与已落库内容不一致则同步更新页面
            if enriched != rawPage.content {
                var updated = rawPage
                updated.content = enriched
                await pageStore.anyUpdatePage(updated, forceDeepScan: forceDeepScan)
            }
            return enriched
        } catch {
            Logger.shared.debug(" [IngestService] RAG pipeline aborted or cancelled: \(error)")
            return sanitized
        }
    }

    /// 从页面内容中智能提取概念并自动应用双链关联
    /// - Parameters:
    ///   - rawPage: 原始已入库页面
    ///   - processedContent: 已处理好的正文
    ///   - pageStore: 数据仓储
    ///   - forceDeepScan: 是否强制深度扫描
    /// - Returns: 关联构建后的页面对象
    private func applyConceptLinks(
        rawPage: KnowledgePage,
        processedContent: String,
        pageStore: any AnyPageStore,
        forceDeepScan: Bool
    ) async -> KnowledgePage {
        let allPages = await pageStore.pages
        let concepts = extractConcepts(from: processedContent, pages: allPages)
        let updatedContent = Self.linkConceptsSafely(content: rawPage.content, concepts: concepts)

        var page = rawPage
        page.content = updatedContent
        await pageStore.anyUpdatePage(page, forceDeepScan: forceDeepScan)
        return page
    }

    /// 安全地将文本中的概念匹配替换为双链（保护已有双链、Markdown 链接与代码块，裁剪空白并按大小写去重）
    static func linkConceptsSafely(content: String, concepts: [String]) -> String {
        var seenLower: Set<String> = []
        let validConcepts = concepts.compactMap { raw -> String? in
            let trimmed = raw.trimmingCharacters(in: .whitespacesAndNewlines)
            guard !trimmed.isEmpty, seenLower.insert(trimmed.lowercased()).inserted else { return nil }
            return trimmed
        }
        guard !validConcepts.isEmpty else { return content }

        // 1. 保护已有双链、Markdown 链接和代码块
        var protectedMap: [String: String] = [:]
        var protectedIndex = 0
        var sanitized = content

        let patterns = [
            #"`{3}[\s\S]*?`{3}"#,
            #"`[^`\n]+`"#,
            #"\[\[[^\]\n]+\]\]"#,
            #"\[([^\]\n]+)\]\(([^)\n]+)\)"#
        ]

        for pattern in patterns {
            if let regex = try? NSRegularExpression(pattern: pattern, options: []) {
                let matches = regex.matches(in: sanitized, options: [], range: NSRange(location: 0, length: (sanitized as NSString).length))
                // 从后往前替换，避免偏移量错乱
                for match in matches.reversed() {
                    let matchedString = (sanitized as NSString).substring(with: match.range)
                    let guardSentinel = "\u{1}\(protectedIndex)\u{1}"
                    protectedMap[guardSentinel] = matchedString
                    sanitized = (sanitized as NSString).replacingCharacters(in: match.range, with: guardSentinel)
                    protectedIndex += 1
                }
            }
        }

        // 2. 按 concept 长度降序匹配并替换为双链占位符
        let sortedConcepts = validConcepts.sorted { $0.count > $1.count }
        var placeholderMap: [String: String] = [:]
        var placeholderIndex = 0
        for concept in sortedConcepts {
            let placeholder = "\u{0}\(placeholderIndex)\u{0}"
            placeholderMap[placeholder] = "[[\(concept)]]"
            let nsContent = sanitized as NSString
            let fullRange = NSRange(location: 0, length: nsContent.length)
            sanitized = nsContent.replacingOccurrences(
                of: concept,
                with: placeholder,
                options: .caseInsensitive,
                range: fullRange
            )
            placeholderIndex += 1
        }

        // 3. 还原双链占位符
        for (placeholder, replacement) in placeholderMap {
            sanitized = sanitized.replacingOccurrences(of: placeholder, with: replacement)
        }

        // 4. 还原受保护的原始区域（代码块、已有链接等）
        for (guardSentinel, original) in protectedMap {
            sanitized = sanitized.replacingOccurrences(of: guardSentinel, with: original)
        }

        return sanitized
    }

    /// 从给定的网络 URL 地址中抓取并摄入网页内容
    /// - Parameters:
    ///   - urlString: 目标网页的 URL 地址字符串
    ///   - forceDeepScan: 是否对网页内容执行强制 AI 深度分析，默认为真
    ///   - llmService: 用于摄入的大语言模型服务 (可选)
    ///   - pageStore: 数据持久化容器仓储
    /// - Returns: 处理完毕后的 `KnowledgePage` 知识页面对象
    /// - Throws: 网页爬取、解析失败或网络异常
    func ingestURL(
        urlString: String,
        forceDeepScan: Bool = true,
        llmService: (any LLMServiceProtocol)? = nil,
        pageStore: any AnyPageStore
    ) async throws -> KnowledgePage {
        let result = try await scraper.fetchMarkdown(from: urlString)
        let content = result.markdown

        // 使用统一的 RAG 摄入管道
        // 注意：ingestRawContent 内部现在已经包含了 pipeline 调用

        return try await ingestRawContent(
            title: result.title,
            content: content,
            type: .source,
            sourceURL: urlString,
            rawSnippet: String(content.prefix(FeatureConstants.IngestLimit.urlRawSnippetLength)),
            forceDeepScan: forceDeepScan,
            llmService: llmService,
            pageStore: pageStore
        )
    }

    /// 从给定的文本内容中智能识别并匹配已有的页面标题，用以自动构建双链关联
    /// - Parameters:
    ///   - content: 待扫描匹配的文本内容
    ///   - pages: 知识库中已存在的所有备选知识页面集合
    /// - Returns: 识别到的现有知识标题字符串列表
    func extractConcepts(from content: String, pages: [KnowledgePage]) -> [String] {
        var found: [String] = []
        // 跳过空或纯空白标题页面，避免误匹配空格并造成 [[   ]] 污染
        let lowerContent = content.lowercased()
        for page in pages {
            let trimmedTitle = page.title.trimmingCharacters(in: .whitespacesAndNewlines)
            if !trimmedTitle.isEmpty && lowerContent.contains(page.title.lowercased()) {
                found.append(page.title)
            }
        }
        return found
    }

    // MARK: - Document Ingestion

    /// Ingest a document file, automatically detecting format and extracting text content.
    /// - Returns: The created KnowledgePage, or nil if extraction failed.
    func ingestDocument(
        at url: URL,
        title: String? = nil,
        type: PageType = .source,
        forceDeepScan: Bool = true,
        pageStore: any AnyPageStore
    ) async -> KnowledgePage? {
        let format = DocumentFormat.detectFormat(from: url)
        let extractedTitle = title ?? url.deletingPathExtension().lastPathComponent

        guard docExtractor.canExtract(format: format) else {
            Logger.shared.warning("Unsupported or" + " unknown document" + " format: \(url.pathExtension)")
            return nil
        }

        do {
            let text = try await docExtractor.extractText(from: url)
            if text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty { return nil }
            return try await ingestRawContent(title: extractedTitle, content: text, type: type, forceDeepScan: forceDeepScan, pageStore: pageStore)
        } catch {
            Logger.shared.error("Failed to" + " extract text" + " from document" + " \(url.path):" + " \(error)", error: error)
            return nil
        }
    }

    /// 过滤目录中的常规文件 URL（排除子目录条目，防止把目录当作文档摄入并拉高进度分母）
    nonisolated internal static func regularFileURLs(in directoryURL: URL) -> [URL]? {
        guard let enumerator = FileManager.default.enumerator(
            at: directoryURL,
            includingPropertiesForKeys: [.isRegularFileKey],
            options: [.skipsHiddenFiles]
        ) else {
            return nil
        }
        return enumerator.compactMap { item -> URL? in
            guard let fileURL = item as? URL,
                  let values = try? fileURL.resourceValues(forKeys: [.isRegularFileKey]),
                  values.isRegularFile == true else {
                return nil
            }
            return fileURL
        }
    }

    /// 批量从指定文件夹目录中导入所有支持的文档实体（带低功耗绿色索引控制）
    /// - Parameters:
    ///   - url: 待扫描的文件夹本地物理路径
    ///   - type: 导入后创建的页面类型，默认来源数据类型
    ///   - pageStore: 数据持久化容器仓储
    /// - Returns: 成功被批量摄入并创建出来的知识页面集合
    func ingestFolder(
        at url: URL,
        type: PageType = .source,
        pageStore: any AnyPageStore
    ) async -> [KnowledgePage] {

        guard let enumeratorArray = Self.regularFileURLs(in: url) else {
            Logger.shared.warning(FeatureConstants.LogDetails.failedTo + FeatureConstants.LogDetails.enumerateFolder + " \(url.path)")
            return []
        }
        guard !enumeratorArray.isEmpty else { return [] }

        let isLowPowerMode = ProcessInfo.processInfo.isLowPowerModeEnabled
        if isLowPowerMode {
            Logger.shared.info(L10n.Ingest.ecoIndexingLowPower)
        }

        let totalCount = enumeratorArray.count
        
        // 接入 TaskCenter (由 TaskCenter 统一触发灵动岛)
        let taskID = await taskCenter.addTask(
            type: .ingest, 
            name: L10n.AI.Task.typeIngest, 
            target: url.lastPathComponent
        )

        return await withTaskGroup(of: (KnowledgePage?, String).self) { group in
            for fileURL in enumeratorArray {
                group.addTask { [self, pageStore, type] in
                    await self.processFolderFile(
                        fileURL,
                        type: type,
                        pageStore: pageStore,
                        isLowPowerMode: isLowPowerMode
                    )
                }
            }

            var results: [KnowledgePage] = []
            var currentIndex = 0
            for await (page, filename) in group {
                currentIndex += 1
                if let p = page { results.append(p) }
                
                // 更新任务中心与灵动岛
                let progress = Double(currentIndex) / Double(totalCount)
                let status = L10n.AI.Status.indexing(currentIndex, totalCount, filename)
                await taskCenter.updateTask(taskID, status: .running(progress: progress, stage: .extraction))
                await taskCenter.updateLatestStatus(status)
            }
            
            if Task.isCancelled {
                await taskCenter.failTask(id: taskID, error: CancellationError().localizedDescription)
            } else {
                // Bug #130 修复：确保完整执行完毕后标记完成
                await taskCenter.completeTask(id: taskID)
            }
            
            return results
        }
    }

    /// 文件夹批量导入中的单文件摄取辅助（带取消校验与低功耗节流）
    private func processFolderFile(
        _ fileURL: URL,
        type: PageType,
        pageStore: any AnyPageStore,
        isLowPowerMode: Bool
    ) async -> (KnowledgePage?, String) {
        let filename = fileURL.lastPathComponent
        guard !Task.isCancelled else { return (nil, filename) }
        if isLowPowerMode {
            let lowPowerCooldownNs: UInt64 = 200_000_000
            try? await Task.sleep(nanoseconds: lowPowerCooldownNs)
        }
        guard !Task.isCancelled else { return (nil, filename) }

        let page = await ingestDocument(at: fileURL, type: type, pageStore: pageStore)
        if page != nil {
            await MainActor.run {
                LocalAnalyticsService.shared.trackEvent(
                    FeatureConstants.AnalyticsKey.documentIngested,
                    properties: [FeatureConstants.AnalyticsKey.format: fileURL.pathExtension]
                )
            }
        }
        return (page, filename)
    }
}

// MARK: - Concrete DependencyKey（AppStore 需要具体类型，非协议类型）

/// IngestService 具体类型的 DependencyKey（P7 迁移：过渡期 liveValue 从 ServiceContainer 解析）
enum IngestServiceConcreteKey: DependencyKey {
    static var liveValue: IngestService {
        ServiceContainer.shared.resolve(IngestService.self)
    }
    static var testValue: IngestService {
        ServiceContainer.shared.resolveOptional(IngestService.self) ?? IngestService()
    }
    static var previewValue: IngestService { testValue }
}

extension DependencyValues {
    /// IngestService 具体类型依赖（非协议类型）
    var ingestServiceConcrete: IngestService {
        get { self[IngestServiceConcreteKey.self] }
        set { self[IngestServiceConcreteKey.self] = newValue }
    }
}
