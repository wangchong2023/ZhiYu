//
//  LLMRefactorService.swift
//  ZhiYu
//
//  Created by Antigravity on 2026/05/23.
//  Copyright © 2026 WangChong. All rights reserved.
//
//  系统层级：[L1] 基础设施层
//  核心职责：实现 LLMRefactor 模块的核心业务逻辑服务。
//
import Foundation
import UFPCore
import Dependencies

/// LLM 知识重构服务
/// 负责扫描知识库内容，通过语义分析建立双向链接并建议页面合并或拆分。
public final class LLMRefactorService: Sendable {
    private let client: any LLMClientProtocol
    private let model: String
    @ObservationIgnored private let promptService: PromptService

    init(client: any LLMClientProtocol, model: String, promptService: PromptService? = nil) {
        self.client = client
        self.model = model
        self.promptService = promptService ?? PromptService(defaults: .standard)
    }

    private enum RefactorConfig {
        static let linkDiscoveryTemperature: Double = 0.1
        static let linkDiscoveryMaxTokens: Int = 500
        static let foldingTemperature: Double = 0.2
        static let foldingMaxTokens: Int = 2000
        static let analyzeMaxTokens: Int = 1000
    }

    // MARK: - 链接发现 (Link Discovery)

    /// 扫描文本以发现潜在的内部链接建议（过滤空白标题并对返回建议裁剪去重）
    func discoverPotentialLinks(content: String, existingTitles: [String]) async throws -> [String] {
        let validTitles = existingTitles
            .map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }
            .filter { !$0.isEmpty }
        let prompt = """
        \(promptService.potentialLinksPrompt)

        
        \(validTitles.joined(separator: ", "))

        
        \"\"\"
        \(content)
        \"\"\"
        """

        let body = LLMRequestBuilder.userOnlyBody(
            model: model,
            userPrompt: prompt,
            temperature: RefactorConfig.linkDiscoveryTemperature,
            maxTokens: RefactorConfig.linkDiscoveryMaxTokens
        )

        let responseContent = try await LLMResponseHandler.sendAndExtract(client: client, body: body)
        var seen: Set<String> = []
        return LLMUtils.parseJSONArray(responseContent).compactMap { item in
            let trimmed = item.trimmingCharacters(in: .whitespacesAndNewlines)
            guard !trimmed.isEmpty, seen.insert(trimmed).inserted else { return nil }
            return trimmed
        }
    }

    // MARK: - 智能折叠 (Smart Folding)

    /// 增量折叠：将新资料合并至现有页面，避免重复（LLM 返回空或纯空白时安全回退拼接，防止覆写销毁原文）
    func foldContent(existingContent: String, newContent: String, title _: String) async throws -> String {
        let prompt = """
        \(promptService.foldingPrompt)

        
        \(existingContent)

        
        \(newContent)
        """

        let body = LLMRequestBuilder.userOnlyBody(
            model: model,
            userPrompt: prompt,
            temperature: RefactorConfig.foldingTemperature,
            maxTokens: RefactorConfig.foldingMaxTokens
        )

        let folded = try await LLMResponseHandler.sendAndExtract(client: client, body: body)
        if folded.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
            if existingContent.isEmpty { return newContent }
            if newContent.isEmpty { return existingContent }
            return existingContent + "\n\n" + newContent
        }
        return folded
    }

    // MARK: - 架构重构建议

    /// 分析一组页面以获取重构建议（合并、拆分、重命名）
    func analyzeForRefactoring(pages: [any KnowledgePageRepresentable]) async throws -> [RefactorSuggestion] {
        let pageData = pages.map { "\($0.title): \($0.content.prefix(LLMConstants.LogPreview.refactorPageContentLength))..." }.joined(separator: "\n---\n")

        let prompt = """
        \(promptService.refactorPrompt)

        
        \(pageData)
        """

        let body = LLMRequestBuilder.userOnlyBody(
            model: model,
            userPrompt: prompt,
            temperature: AppConfig.AI.defaultTemperature,
            maxTokens: RefactorConfig.analyzeMaxTokens
        )

        let responseContent = try await LLMResponseHandler.sendAndExtract(client: client, body: body)
        return LLMUtils.parseRefactorSuggestions(responseContent)
    }
}

// MARK: - 辅助模型

/// 重构建议模型 (对齐 DTO)
public typealias RefactorSuggestion = RefactorSuggestionDTO
