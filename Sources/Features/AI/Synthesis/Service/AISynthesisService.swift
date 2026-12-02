//
//  AISynthesisService.swift
//  ZhiYu
//
//  Created by Antigravity on 2026/05/23.
//  Copyright © 2026 WangChong. All rights reserved.
//
//  系统层级：[L2] 业务功能层
//  核心职责：实现 AISynthesis 模块的核心业务逻辑服务。
//
import Foundation
import UFPCore
import Dependencies

/// AI 知识综合服务 (L1 领域层)
/// 负责具体的业务 Prompt 编排与结果解析，解耦 LLMService。
actor AISynthesisService: AISynthesisServiceProtocol {
    nonisolated static let shared = AISynthesisService()

    @Dependency(\.logger) private var logger: any LoggerProtocol
    @Dependency(\.taskCenter) private var taskCenter
    private var llm: any LLMServiceProtocol
    @ObservationIgnored private let promptService: PromptService

    /// 动态解析最新的 LLMService 实例，防止持有失效句柄
    private var currentLLM: any LLMServiceProtocol {
        if let liveLLM = ServiceContainer.shared.resolveOptional((any LLMServiceProtocol).self) {  // inject_exempt: actor 内 computed property 需可选降级，@Dependency 返回非可选会 crash
            return liveLLM
        }
        return llm
    }

    public init(
        llm: (any LLMServiceProtocol)? = nil,
        promptService: PromptService? = nil
    ) {
        if let customLLM = llm {
            self.llm = customLLM
        } else if let resolved = ServiceContainer.shared.resolveOptional((any LLMServiceProtocol).self) {  // inject_exempt: actor init 需可选降级，@Dependency 返回非可选会 crash
            self.llm = resolved
        } else {
            self.llm = runOnMainSync { LLMService.shared }
        }
        self.promptService = promptService ?? PromptService(defaults: .standard)
    }

    /// 输入截断保护：超长内容统一截断至 PromptConstants.TokenLimits.maxSynthesisInputLength
    private func truncated(_ content: String) -> String {
        String(content.prefix(PromptConstants.TokenLimits.maxSynthesisInputLength))
    }

    /// 摘要
    /// - Parameter content: content
    /// - Returns: 字符串
    func summarize(content: String) async throws -> String {
        let result = try await currentLLM.generate(prompt: buildPrompt(promptService.summaryPrompt, content: content), systemPrompt: L10n.AI.Prompt.System.summarize)
        return SynthesisProcessor.cleanMarkdown(result)
    }

    /// 生成思维导图 (Mermaid)
    func generateMindMap(content: String) async throws -> String {
        try await generateMindMap(content: content, requireResult: false)
    }

    func generateMindMap(content: String, requireResult: Bool) async throws -> String {
        let result = try await currentLLM.generate(prompt: buildPrompt(promptService.mindmapPrompt, content: content), systemPrompt: L10n.AI.Prompt.System.mindmap)
        if requireResult {
            try validateSynthesisResult(result)
            try validateMermaidDeclaration(result, isMindmap: true)
        }
        return formatMermaidOrFallback(result: result, fallbackPrefix: ProcessorConstants.MermaidSyntax.mindmap) {
            SynthesisProcessor.convertMarkdownToListMindmap(result, title: L10n.AI.Synthesis.Mindmap.title)
        }
    }

    /// 提取Actions
    /// - Parameter content: content
    /// - Returns: 字符串
    func extractActions(content: String) async throws -> String {
        let result = try await currentLLM.generate(prompt: buildPrompt(promptService.actionPrompt, content: content), systemPrompt: L10n.AI.Prompt.System.actions)
        return SynthesisProcessor.cleanMarkdown(result)
    }

    /// 生成Presentation
    /// - Parameter content: content
    /// - Returns: 字符串
    /// 生成Presentation
    /// - Parameter content: content
    /// - Returns: 字符串
    func generatePresentation(content: String, fallbackSource: String? = nil, propagateErrors: Bool = false) async throws -> String {
        try await runSynthesisPipeline(
            content: content,
            basePrompt: promptService.slidesPrompt,
            systemPrompt: L10n.AI.Prompt.System.slides,
            fallback: SynthesisProcessor.generateFallbackPresentation(from: fallbackSource ?? content, title: L10n.AI.Prompt.Expert.Slides.title),
            propagateErrors: propagateErrors
        )
    }

    /// 生成测验题
    func generateQuiz(content: String, fallbackSource: String? = nil, propagateErrors: Bool = false) async throws -> String {
        let schemaInstruction = "\n\nPlease output valid raw JSON adhering to the JSON Schema below (no markdown block tags):\n" + PromptConstants.Schemas.quizJSONSchema
        let prompt = promptService.quizPrompt + promptService.languageInstruction + schemaInstruction + "\n\n\n\(truncated(content))"
        let quizTitle = L10n.AI.Prompt.Quiz.defaultTitle

        let systemPrompt = L10n.AI.Prompt.System.quiz(quizTitle)
        let rawResult = try await generateAllowingFallback(prompt: prompt, systemPrompt: systemPrompt, propagateErrors: propagateErrors)

        // 使用专用的 QuizProcessor 进行解析与格式转换
        if QuizProcessor.canDecodeAsQuizModel(rawResult) {
            return rawResult
        }

        if let formatted = QuizProcessor.convertJSONToMarkdown(rawResult) {
            return formatted
        }

        if rawResult.utf8.count >= AppConstants.ExportLimits.minValidSynthesisTextBytes {
            return rawResult
        }

        return SynthesisProcessor.generateFallbackQuiz(from: fallbackSource ?? content, title: L10n.AI.Prompt.Quiz.defaultTitle)
    }

    /// 生成信息图表 (Mermaid)
    func generateInfographic(content: String, fallbackSource: String? = nil, propagateErrors: Bool = false) async throws -> String {
        let rawResult = try await generateAllowingFallback(prompt: buildPrompt(promptService.infographicPrompt, content: content), systemPrompt: L10n.AI.Prompt.System.infographic, propagateErrors: propagateErrors)
        if propagateErrors {
            try validateMermaidDeclaration(rawResult, isMindmap: false)
        }
        return await formatOrFallbackInfographic(rawResult: rawResult, content: fallbackSource ?? content)
    }

    /// 生成Report
    /// - Parameter content: content
    /// - Returns: 字符串
    func generateReport(content: String, fallbackSource: String? = nil, propagateErrors: Bool = false) async throws -> String {
        try await runSynthesisPipeline(
            content: content,
            basePrompt: promptService.reportPrompt,
            systemPrompt: L10n.AI.Prompt.System.report,
            fallback: SynthesisProcessor.generateFallbackReport(from: fallbackSource ?? content, title: L10n.AI.Prompt.Expert.Report.title),
            propagateErrors: propagateErrors
        )
    }

    /// 知识深度扩充：对现有内容进行多维度深挖与背景补充
    func expandKnowledge(content: String, fallbackSource: String? = nil, propagateErrors: Bool = false) async throws -> String {
        try await runSynthesisPipeline(
            content: content,
            basePrompt: promptService.expansionPrompt,
            systemPrompt: L10n.AI.Prompt.System.expansion,
            fallback: SynthesisProcessor.generateFallbackExpansion(from: fallbackSource ?? content, title: L10n.Knowledge.Page.AI.expansion),
            propagateErrors: propagateErrors
        )
    }

    /// 统一执行合成管道（消除 generatePresentation/generateReport/expandKnowledge 重复的 buildPrompt + executeSynthesisPipeline 链）
    private func runSynthesisPipeline(content: String, basePrompt: String, systemPrompt: String, fallback: String, propagateErrors: Bool) async throws -> String {
        let prompt = buildPrompt(basePrompt, content: content)
        return try await executeSynthesisPipeline(
            prompt: prompt,
            systemPrompt: systemPrompt,
            fallback: { _ in fallback },
            propagateErrors: propagateErrors
        )
    }

    /// 统一构建合成 Prompt：基础 Prompt + 语言指令 + 截断内容
    private func buildPrompt(_ basePrompt: String, content: String) -> String {
        basePrompt + promptService.languageInstruction + "\n\n\n\(truncated(content))"
    }

    /// 信息图表格式化或降级回退
    private func formatOrFallbackInfographic(rawResult: String, content: String) async -> String {
        formatMermaidOrFallback(result: rawResult, fallbackPrefix: ProcessorConstants.MermaidSyntax.graphTD) {
            SynthesisProcessor.generateFallbackInfographic(from: content, title: L10n.Knowledge.Page.AI.infographic)
        }
    }

    /// Mermaid 格式化或降级回退（消除 generateMindMap 与 formatOrFallbackInfographic 重复的 formatMermaid + 空值检查 + 降级链）
    private func formatMermaidOrFallback(result: String, fallbackPrefix: String, fallback: () -> String) -> String {
        let formatted = SynthesisProcessor.formatMermaid(result, fallbackPrefix: fallbackPrefix)
        if formatted.isEmpty || formatted.utf8.count < AppConstants.ExportLimits.minValidSynthesisTextBytes {
            return fallback()
        }
        return formatted
    }

    /// 调用底层 LLM 并在非取消错误时返回空串触发本地降级；显式传播 CancellationError 防取消语义被吞
    private func generateAllowingFallback(prompt: String, systemPrompt: String, propagateErrors: Bool = false) async throws -> String {
        try Task.checkCancellation()
        do {
            let result = try await currentLLM.generate(prompt: prompt, systemPrompt: systemPrompt)
            if propagateErrors {
                try validateSynthesisResult(result)
            }
            return result
        } catch is CancellationError {
            throw CancellationError()
        } catch {
            if Task.isCancelled {
                throw CancellationError()
            }
            if propagateErrors {
                throw error
            }
            return ""
        }
    }

    private func validateSynthesisResult(_ result: String) throws {
        guard result.trimmingCharacters(in: .whitespacesAndNewlines).utf8.count >= AppConstants.ExportLimits.minValidSynthesisTextBytes else {
            throw AppError.synthesis(L10n.AI.Synthesis.Error.invalidResult, code: -3)
        }
    }

    /// 要求图表声明位于独立代码行，避免把推理文字拼成图表。
    private func validateMermaidDeclaration(_ result: String, isMindmap: Bool) throws {
        let prefixes = isMindmap
            ? [ProcessorConstants.MermaidSyntax.mindmap]
            : [ProcessorConstants.MermaidSyntax.graph, ProcessorConstants.MermaidSyntax.flowchart]
        let hasDeclaration = result.components(separatedBy: .newlines).contains { line in
            let trimmed = line.trimmingCharacters(in: .whitespaces)
            return prefixes.contains { trimmed == $0 || trimmed.hasPrefix($0 + ProcessorConstants.Whitespace.space) }
        }
        guard hasDeclaration else {
            throw AppError.synthesis(L10n.AI.Synthesis.Error.invalidResult, code: -3)
        }
    }

    private func executeSynthesisPipeline(
        prompt: String,
        systemPrompt: String,
        fallback: (String) -> String,
        propagateErrors: Bool
    ) async throws -> String {
        let rawResult = try await generateAllowingFallback(prompt: prompt, systemPrompt: systemPrompt, propagateErrors: propagateErrors)
        let cleaned = SynthesisProcessor.cleanMarkdown(rawResult)
        if cleaned.utf8.count >= AppConstants.ExportLimits.minValidSynthesisTextBytes {
            return cleaned
        }
        return fallback(rawResult)
    }

    /// 针对具体的 Lint 问题提供 AI 修复建议
    func suggestFix(issue: LintIssue, pages: [KnowledgePage]) async throws -> String {
        // Bug #126 修复：直接用 id 查 content，避免重名页面取错内容
        let targetPage = pages.first(where: { $0.id == issue.pageID })
        let pageTitle = targetPage?.title ?? L10n.Common.unknown
        let pageContent = targetPage?.content ?? ""
        let otherTitles = pages.map { $0.title }.filter { $0 != pageTitle }

        let prompt = """
        \(promptService.fixSuggestionPrompt)
        \(promptService.languageInstruction)

        \(L10n.AI.LLM.Prompt.pageTitle)\(pageTitle)
        \(L10n.AI.LLM.Prompt.issueDesc)\(issue.message)
        \(L10n.AI.LLM.Prompt.issueType)\(issue.type.icon)

        \(L10n.AI.LLM.Prompt.pageContentSnippet)
        \"\"\"
        \(pageContent.prefix(FeatureConstants.AISynthesis.suggestFixContentSnippetPrefix))
        \"\"\"

        \(L10n.AI.LLM.Prompt.otherPageTitles)
        \(otherTitles.prefix(FeatureConstants.AISynthesis.suggestFixOtherTitlesPrefix).joined(separator: ", "))
        """

        let systemPrompt = L10n.AI.Prompt.System.suggestFix
        return try await currentLLM.generate(prompt: prompt, systemPrompt: systemPrompt)
    }

    /// 自动生成启发式问题：分析知识库并推荐 3 个最值得深挖的问题
    func generateInsightfulQuestions(pages: [KnowledgePage]) async throws -> [String] {
        guard !pages.isEmpty else { return [] }

        let pageSummaries = pages.sorted(by: { $0.updatedAt > $1.updatedAt })
            .prefix(FeatureConstants.AISynthesis.insightQuestionsPagePrefix)
            .map { "\($0.title): \($0.content.prefix(FeatureConstants.AISynthesis.insightQuestionsContentPrefix))..." }
            .joined(separator: "\n")

        let prompt = """
        \(promptService.insightQuestionsPrompt)
        \(promptService.languageInstruction)


        \(pageSummaries)
        """

        // 诊断日志（logger 通过 @Dependency 注入）
        logger.debug("[InsightQuestions] Prompt(前500): \(String(prompt.prefix(500)))")

        let systemPrompt = L10n.AI.Prompt.System.insightQuestions
        let result = try await currentLLM.generate(prompt: prompt, systemPrompt: systemPrompt)
        logger.debug("[InsightQuestions] 原始响应(前300): \(String(result.prefix(300)))")
        return LLMUtils.parseJSONArray(result)
    }

    /// 根据对话上下文，预测用户可能还会问的 3 个问题
    /// - Parameters:
    ///   - history: 当前对话的历史记录
    ///   - pages: 相关知识库页面列表
    /// - Returns: 预测的 3 个问题字符串列表
    func predictFollowUpQuestions(history: [ChatMessage], pages: [KnowledgePage]) async throws -> [String] {
        guard !history.isEmpty else { return [] }

        // 提取最近最多 10 条消息（5 轮对话）以作为大模型预测的基础上下文
        let recentMessages = history.suffix(FeatureConstants.AISynthesis.followUpHistorySuffix)
            .map { "\($0.role == .user ? "User" : "Assistant"): \($0.content)" }
            .joined(separator: "\n")

        let prompt = L10n.AI.Prompt.predictQuestions(recentMessages)

        logger.debug("[PredictQuestions] Prompt: \(String(prompt.prefix(500)))")
        let result = try await currentLLM.generate(
            prompt: prompt,
            systemPrompt: L10n.AI.Prompt.predictQuestionsSystem
        )
        logger.debug("[PredictQuestions] LLM Response: \(result)")
        
        return LLMUtils.parseJSONArray(result)
    }

    /// 统一合成入口 (Facade)
    func synthesize(type: SynthesisStore.SynthesisType, content: String) async throws -> String {
        switch type {
        case .mindmap:
            updateStatus(L10n.AI.Status.structuring)
            return try await generateMindMap(content: content, requireResult: true)
        case .quiz:
            updateStatus(L10n.AI.Status.extracting)
            return try await generateQuiz(content: content, propagateErrors: true)
        case .slides:
            updateStatus(L10n.AI.Status.organizing)
            return try await generatePresentation(content: content, propagateErrors: true)
        case .report:
            updateStatus(L10n.AI.Status.synthesizing)
            return try await generateReport(content: content, propagateErrors: true)
        case .infographic:
            updateStatus(L10n.AI.Status.visualizing)
            return try await generateInfographic(content: content, propagateErrors: true)
        case .expansion:
            updateStatus(L10n.AI.Status.digging)
            return try await expandKnowledge(content: content, propagateErrors: true)
        }
    }

    private func updateStatus(_ text: String) {
        let center = taskCenter
        Task { @MainActor in
            center.updateLatestStatus(text)
        }
    }
}
