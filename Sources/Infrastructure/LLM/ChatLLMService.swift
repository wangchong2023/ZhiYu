//
//  ChatLLMService.swift
//  ZhiYu
//
//  Created by Antigravity on 2026/05/23.
//  Copyright © 2026 WangChong. All rights reserved.
//
//  系统层级：[L1] 基础设施层
//  核心职责：实现 ChatLLM 模块的核心业务逻辑服务。
//
import Foundation
import ZhiYuDomain
import UFPCore
import Combine
import Dependencies

/// 大模型对话与文本生成基础设施服务
/// 遵循并实现 `LLMChatServiceProtocol` 契约，支持响应式状态变化。
@MainActor
public final class ChatLLMService: NSObject, LLMChatServiceProtocol {
    /// 配置管理器，热重载 API 参数
    @ObservationIgnored @Dependency(\.llmConfigManager) private var configManager: LLMConfigManager
    
    /// AI 吞吐指标记录器
    @ObservationIgnored @Dependency(\.aiAnalyticsService) private var analytics: AIAnalyticsService

    /// LLMContextBuilder 工厂闭包 — 生产环境创建默认实例，测试环境可注入 mock
    @ObservationIgnored private let contextBuilderFactory: @Sendable () -> LLMContextBuilder

    /// 指示当前大模型服务是否使能开启
    public var isEnabled: Bool {
        configManager.isEnabled
    }

    /// 生产环境初始化器
    public override init() {
        self.contextBuilderFactory = { LLMContextBuilder() }
        super.init()
    }

    /// 测试环境初始化器 — 允许注入自定义 LLMContextBuilder 工厂
    /// - Parameter contextBuilderFactory: 返回自定义 LLMContextBuilder 的工厂闭包
    init(contextBuilderFactory: @escaping @Sendable () -> LLMContextBuilder) {
        self.contextBuilderFactory = contextBuilderFactory
        super.init()
    }
    
    /// 执行一问一答生成推理
    ///
    /// - Parameters:
    ///   - prompt: 提示词
    ///   - systemPrompt: 系统设定
    /// - Returns: 生成纯文本结果
    public func generate(prompt: String, systemPrompt: String, maxTokens: Int = PromptConstants.TokenLimits.defaultMaxOutputTokens) async throws -> String {
        guard isEnabled, !configManager.apiKey.isEmpty else {
            throw LLMError.notConfigured
        }
        let client = LLMClient(baseURL: configManager.baseURL, apiKey: configManager.apiKey)
        let sanitizedPrompt = PromptSanitizer.shared.sanitize(prompt)
        let body = LLMRequestBuilder.systemUserBody(
            model: configManager.model,
            systemPrompt: systemPrompt,
            userPrompt: sanitizedPrompt,
            temperature: AppConfig.AI.defaultTemperature,
            maxTokens: maxTokens
        )

        return try await LLMResponseHandler.sendRecordAndExtract(
            client: client,
            body: body,
            model: configManager.model,
            analytics: analytics
        )
    }
    
    /// 执行核心会话对话
    ///
    /// - Parameters:
    ///   - query: 查询问句
    ///   - history: 历史纪录
    ///   - pages: 关联的知识背景页面
    /// - Returns: 会话响应数据
    public func chat(query: String, history: [ChatMessageDTO], pages: [any KnowledgePageRepresentable]) async throws -> ChatMessageDTO {
        guard isEnabled, !configManager.apiKey.isEmpty else {
            throw LLMError.notConfigured
        }
        let client = LLMClient(baseURL: configManager.baseURL, apiKey: configManager.apiKey)
        let chatService = LLMChatService(client: client, model: configManager.model)

        // 1. 对 query 进行消毒过滤并构建脱敏上下文
        let sanitizedQuery = PromptSanitizer.shared.sanitize(query)
        let contextBuilder = contextBuilderFactory()
        let anonResult = await buildAnonymizedContext(
            sanitizedQuery: sanitizedQuery,
            history: history,
            pages: pages,
            contextBuilder: contextBuilder
        )

        // 2. 调用底层的 chatService 执行物理会话
        let response = try await chatService.chat(systemPrompt: anonResult.anonSystemPrompt, query: anonResult.anonQuery, history: anonResult.anonHistory)

        // 🔓 端侧还原 (SR-12)
        let deanonymizedResponse = contextBuilder.deanonymize(response, mapping: anonResult.currentMapping)

        return ChatMessageDTO(
            id: UUID(),
            role: .assistant,
            content: deanonymizedResponse,
            timestamp: Date(),
            relatedPageIDs: pages.map { $0.id }
        )
    }
    
    /// 执行流式会话对话，支持打字机吐字渲染
    ///
    /// - Parameters:
    ///   - query: 查询问句
    ///   - history: 历史纪录
    ///   - pages: 关联的知识背景页面
    /// - Returns: 流式字符串抛出流
    public func chatStream(query: String, history: [ChatMessageDTO], pages: [any KnowledgePageRepresentable]) -> AsyncThrowingStream<String, Error> {
        guard isEnabled, !configManager.apiKey.isEmpty else {
            return AsyncThrowingStream { continuation in
                continuation.finish(throwing: LLMError.notConfigured)
            }
        }

        let client = LLMClient(baseURL: configManager.baseURL, apiKey: configManager.apiKey)
        let chatService = LLMChatService(client: client, model: configManager.model)
        let sanitizedQuery = PromptSanitizer.shared.sanitize(query)

        let (stream, continuation) = AsyncThrowingStream<String, Error>.makeStream()

        // 1. 使用后台异步任务生成上下文与启动流式返回，并绑定 onTermination 取消上游请求
        let streamTask = Task {
            do {
                try Task.checkCancellation()
                let contextBuilder = contextBuilderFactory()
                let anonResult = await buildAnonymizedContext(
                    sanitizedQuery: sanitizedQuery,
                    history: history,
                    pages: pages,
                    contextBuilder: contextBuilder
                )
                try Task.checkCancellation()

                var streamDeanonymizer = StreamDeanonymizer(
                    mapping: anonResult.currentMapping,
                    deanonymize: { contextBuilder.deanonymize($0, mapping: $1) }
                )
                let sseStream = chatService.streamChat(systemPrompt: anonResult.anonSystemPrompt, query: anonResult.anonQuery, history: anonResult.anonHistory)
                for try await chunk in sseStream {
                    try Task.checkCancellation()
                    // 🔓 端侧还原 (SR-12)：跨 chunk 安全缓冲还原占位符，避免 `[ENTITY` + `_A]` 被拆分泄露
                    let output = streamDeanonymizer.process(chunk)
                    if !output.isEmpty {
                        continuation.yield(output)
                    }
                }
                let remaining = streamDeanonymizer.flush()
                if !remaining.isEmpty {
                    continuation.yield(remaining)
                }
                continuation.finish()
            } catch is CancellationError {
                continuation.finish()
            } catch {
                continuation.finish(throwing: error)
            }
        }

        continuation.onTermination = { _ in
            streamTask.cancel()
        }

        return stream
    }

    /// 流式占位符跨 chunk 安全还原器：
    /// 若 chunk 尾部包含未闭合的 `[` 且可能是脱敏占位符前缀，暂存至下一 chunk 拼接后再还原，流结束时 flush。
    internal struct StreamDeanonymizer {
        private let mapping: [String: String]
        private let deanonymize: (String, [String: String]) -> String
        private let maxPlaceholderLength: Int
        private var pendingBuffer: String = ""

        init(mapping: [String: String], deanonymize: @escaping (String, [String: String]) -> String) {
            self.mapping = mapping
            self.deanonymize = deanonymize
            self.maxPlaceholderLength = mapping.keys.map(\.count).max() ?? 0
        }

        mutating func process(_ chunk: String) -> String {
            guard !mapping.isEmpty else { return chunk }
            let combined = pendingBuffer + chunk
            pendingBuffer = ""

            // 查找最后一个 '['，若其后无闭合 ']' 且长度在可能占位符范围内，暂存该尾部等待下一 chunk
            if let openIndex = combined.lastIndex(of: "["),
               !combined[openIndex...].contains("]") {
                let tail = String(combined[openIndex...])
                if tail.count < maxPlaceholderLength,
                   mapping.keys.contains(where: { $0.hasPrefix(tail) }) {
                    pendingBuffer = tail
                    let safePrefix = String(combined[..<openIndex])
                    return safePrefix.isEmpty ? "" : deanonymize(safePrefix, mapping)
                }
            }

            return deanonymize(combined, mapping)
        }

        mutating func flush() -> String {
            guard !pendingBuffer.isEmpty else { return "" }
            let tail = pendingBuffer
            pendingBuffer = ""
            return deanonymize(tail, mapping)
        }
    }

    // MARK: - 辅助方法

    /// 构建脱敏后的会话上下文（系统提示词 + 查询 + 历史）
    /// - Parameters:
    ///   - sanitizedQuery: 已消毒的查询字符串
    ///   - history: 历史会话消息
    ///   - pages: 关联的知识背景页面
    ///   - contextBuilder: 上下文构建器
    /// - Returns: 脱敏后的上下文结果
    private func buildAnonymizedContext(
        sanitizedQuery: String,
        history: [ChatMessageDTO],
        pages: [any KnowledgePageRepresentable],
        contextBuilder: LLMContextBuilder
    ) async -> LLMAnonymizationHelper.AnonymizationResult {
        let (context, _) = await contextBuilder.buildRelevantContext(query: sanitizedQuery)
        let sandboxedContext = PromptSanitizer.shared.wrapInSandbox(context)
        let systemPrompt = contextBuilder.buildSystemPrompt(pages: pages) + "\n\n" + sandboxedContext

        // 🔒 端侧 NER 脱敏 (SR-12)：防止敏感信息发送给云端 LLM
        return LLMAnonymizationHelper.anonymize(
            systemPrompt: systemPrompt,
            query: sanitizedQuery,
            history: history,
            contextBuilder: contextBuilder
        )
    }
}
