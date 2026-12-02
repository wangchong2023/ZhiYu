//
//  AIAnalyticsService.swift
//  ZhiYu
//
//  Created by Antigravity on 2026/05/23.
//  Copyright © 2026 WangChong. All rights reserved.
//
//  系统层级：[L1] 基础设施层
//  核心职责：实现 AIAnalytics 模块的核心业务逻辑服务。
//
import Foundation
import UFPCore
import Dependencies

/// AI 指标分析服务契约 (L1-Infra)
public protocol AIAnalyticsServiceProtocol: Sendable {
    /// 记录单次 LLM 调用指标
    func recordUsage(model: String, response: [String: Any], latency: Int)

    /// 执行 RAG 性能指标异步计算与评估（含检索源标注）
    func recordRAGMetrics(
        query: String,
        response: String,
        context: String,
        sources: [KnowledgeSource]?,
        systemPrompt: String,
        modelName: String,
        latency: Int
    )
}

/// AI 指标分析服务 (L1-Infra)
public struct AIAnalyticsService: AIAnalyticsServiceProtocol, Sendable {
    @Dependency(\.ragGovernanceRepository) private var governance: any RAGGovernanceRepository
    @Dependency(\.ragEvaluationService) private var evalService: RAGEvaluationService

    private let isEnabled: Bool

    /// 初始化分析服务
    /// - Parameter isEnabled: 是否启用后台指标收集（生产默认启用，测试环境可通过注入禁用以保证并发隔离）
    public init(isEnabled: Bool = true) {
        self.isEnabled = isEnabled
    }

    private enum AnalyticsConstants {
        static let usageKey = "usage"
        static let promptTokensKey = "prompt_tokens"
        static let completionTokensKey = "completion_tokens"
        static let minValidCount: Int = 0
        static let minCharsPerToken: Int = 1
    }

    internal struct UsageMetrics: Equatable, Sendable {
        let model: String
        let promptTokens: Int
        let completionTokens: Int
        let latencyMS: Int
    }

    /// 提取并清洗 LLM 用量指标：拦截空白模型名，兼容 Int/NSNumber，并钳位负数 Token 与负延迟
    internal static func extractSafeUsageMetrics(
        model: String,
        response: [String: Any],
        latency: Int
    ) -> UsageMetrics? {
        let trimmedModel = model.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmedModel.isEmpty,
              let usage = response[AnalyticsConstants.usageKey] as? [String: Any],
              let rawPrompt = (usage[AnalyticsConstants.promptTokensKey] as? NSNumber)?.intValue,
              let rawCompletion = (usage[AnalyticsConstants.completionTokensKey] as? NSNumber)?.intValue else {
            return nil
        }
        return UsageMetrics(
            model: trimmedModel,
            promptTokens: max(AnalyticsConstants.minValidCount, rawPrompt),
            completionTokens: max(AnalyticsConstants.minValidCount, rawCompletion),
            latencyMS: max(AnalyticsConstants.minValidCount, latency)
        )
    }

    /// 记录单次 LLM 调用指标
    public func recordUsage(model: String, response: [String: Any], latency: Int) {
        guard isEnabled,
              let metrics = Self.extractSafeUsageMetrics(model: model, response: response, latency: latency) else {
            return
        }

        let governance = self.governance
        Task.detached(priority: .background) {
            await AIAnalyticsService.logCallAndTokenUsage(
                governance: governance,
                model: metrics.model,
                promptTokens: metrics.promptTokens,
                completionTokens: metrics.completionTokens,
                latency: metrics.latencyMS
            )
        }
    }

    /// 执行 RAG 性能指标异步计算与评估（含检索源标注）
    /// - Parameter sources: 检索到的信源列表，传入时触发 Hit Rate/MRR/NDCG 数据记录
    public func recordRAGMetrics(
        query: String,
        response: String,
        context: String,
        sources: [KnowledgeSource]? = nil,
        systemPrompt: String,
        modelName: String,
        latency: Int
    ) {
        guard isEnabled else { return }
        let trimmedModel = modelName.trimmingCharacters(in: .whitespacesAndNewlines)
        let safeLatency = max(AnalyticsConstants.minValidCount, latency)

        let governance = self.governance
        let evalService = self.evalService
        Task.detached(priority: .background) {
            let charsPerToken = max(AnalyticsConstants.minCharsPerToken, PromptConstants.TokenLimits.charactersPerToken)
            let promptTokens = (systemPrompt.count + query.count) / charsPerToken
            let completionTokens = response.count / charsPerToken

            if !trimmedModel.isEmpty {
                await AIAnalyticsService.logCallAndTokenUsage(
                    governance: governance,
                    model: trimmedModel,
                    promptTokens: promptTokens,
                    completionTokens: completionTokens,
                    latency: safeLatency
                )
            }
            _ = await evalService.evaluate(query: query, answer: response, context: context, sources: sources)
        }
    }

    /// 异步记录 LLM 调用与 Token 用量至治理仓储（容错吞错）
    /// - Parameters:
    ///   - governance: 治理仓储
    ///   - model: 模型名
    ///   - promptTokens: 输入 token 数
    ///   - completionTokens: 输出 token 数
    ///   - latency: 调用延迟（毫秒）
    private static func logCallAndTokenUsage(
        governance: any RAGGovernanceRepository,
        model: String,
        promptTokens: Int,
        completionTokens: Int,
        latency: Int
    ) async {
        _ = try? await governance.logCall(model: model, promptTokens: promptTokens, completionTokens: completionTokens, latencyMS: latency, status: AppConstants.Storage.defaultCallStatus)
        _ = try? await governance.logTokenUsage(model: model, promptTokens: promptTokens, completionTokens: completionTokens)
    }
}

// MARK: - DependencyKey 注册

/// AIAnalyticsService 的 DependencyKey（P7 迁移：过渡期 liveValue 从 ServiceContainer 解析）
public enum AIAnalyticsServiceKey: DependencyKey {
    public static var liveValue: AIAnalyticsService {
        ServiceContainer.shared.resolve(AIAnalyticsService.self)
    }

    public static var testValue: AIAnalyticsService {
        ServiceContainer.shared.resolveOptional(AIAnalyticsService.self) ?? AIAnalyticsService(isEnabled: false)
    }
    public static var previewValue: AIAnalyticsService { testValue }
}

extension DependencyValues {
    /// AI 指标分析服务依赖
    public var aiAnalyticsService: AIAnalyticsService {
        get { self[AIAnalyticsServiceKey.self] }
        set { self[AIAnalyticsServiceKey.self] = newValue }
    }
}
