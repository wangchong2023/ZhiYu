//
//  KnowledgeInsightService.swift
//  ZhiYu
//
//  Created by Antigravity on 2026/05/23.
//  Copyright © 2026 WangChong. All rights reserved.
//
//  系统层级：[L2] 业务功能层
//  核心职责：实现 KnowledgeInsight 模块的核心业务逻辑服务。
//
import Foundation
import UFPCore
import Dependencies

/// 知识见解服务配置常量
private enum InsightConfig {
    /// 每日召回内容截断长度
    static let contentPrefixLength = 500
    /// 最近修改天数阈值
    static let recentDays = 3
    /// 长期记忆窗口起始天数（较早的时间点）
    static let longTermStaleWindowStartDays = 90
    /// 长期记忆窗口结束天数（较近的时间点）
    static let longTermStaleWindowEndDays = 30
    /// 周报回看天数
    static let weeklyDays = 7
    /// 爆发式增长阈值
    static let explosiveGrowthThreshold = 5
    /// Top 关键词数量
    static let topKeywordsCount = 5
    /// 日期格式（缓存 key）
    static let cacheDateFormat = "yyyyMMdd"
    /// 默认 Vault 隔离域标识（无活跃 Vault 时的回退键）
    static let defaultVaultScope = "default"
    /// 错误码
    static let errorCode = -2
}

/// 知识见解服务 (PM 视角：价值闭环)
/// 负责生成知识周报与核心趋势分析。
actor KnowledgeInsightService {
    init() {}

    public struct WeeklyInsight: Codable, Equatable {
        public let dateRange: String
        public let totalNewPages: Int
        public let topKeywords: [String]
        public let aiSummary: String
        public let growthTraction: String // 增长趋势描述
    }

    public struct DailyRecap: Codable, Equatable {
        public let targetPageID: UUID
        public let targetPageTitle: String
        public let insight: String
        public let suggestedConnection: String
    }

    /// 生成每日主动召回见解 (Smart Recall)
    /// 每天仅生成一次，结果缓存至 UserDefaults。用户手动刷新时跳过缓存。
    func generateDailyRecap(pages: [KnowledgePage], llmService: any LLMServiceProtocol, forceRefresh: Bool = false) async throws -> DailyRecap {
        guard !pages.isEmpty else { throw AppError.insight(L10n.Dashboard.insight.addPagesFirst) }

        // 1. 捕获初始 Vault 作用域并尝试加载有效缓存（防止生成期间切库后跨库污染缓存）
        let capturedVaultScope = await activeVaultScope()
        if let cached = await loadValidCache(pages: pages, forceRefresh: forceRefresh, vaultScope: capturedVaultScope) {
            return cached
        }

        updateStatus(L10n.AI.Status.extracting)

        // 2. 挑选目标页面以供 RAG 分析
        let target = try selectTargetPage(pages: pages)
        
        let now = Date()
        let calendar = Calendar.current
        guard let recentThreshold = calendar.date(byAdding: .day, value: -InsightConfig.recentDays, to: now) else {
            throw AppError.insight(L10n.Insight.dateCalculationFailed, code: InsightConfig.errorCode)
        }
        let recentPages = pages.filter { $0.updatedAt >= recentThreshold }
        let recentFocus = recentPages.isEmpty ? L10n.Insight.InsightSection.Daily.noUpdate : recentPages.map { $0.title }.joined(separator: " ")

        let prompt = L10n.Dashboard.insight.daily.promptRecent(recentFocus, target.title, String(target.content.prefix(InsightConfig.contentPrefixLength)))

        let response = try await llmService.generate(prompt: prompt, systemPrompt: L10n.Dashboard.insight.daily.systemPrompt)
        updateStatus(L10n.AI.Status.generating)

        // 4. 提取并解析 LLM 的回复；仅当仍处于同一 Vault 时才写入缓存
        let recap = parseDailyRecapResponse(response, target: target)
        if await activeVaultScope() == capturedVaultScope {
            await saveCachedDailyRecap(recap, vaultScope: capturedVaultScope)
        }
        return recap
    }

    /// 载入满足数据完整度的今日见解缓存
    /// 缓存命中需同时满足：非强制刷新 + 缓存存在 + 缓存中的目标页面仍在当前页面列表中
    /// 最后一条校验避免用户删除页面后仍看到引用已删除页面 ID 的过期洞察
    private func loadValidCache(pages: [KnowledgePage], forceRefresh: Bool, vaultScope: String) async -> DailyRecap? {
        guard !forceRefresh, let cached = await loadCachedDailyRecap(vaultScope: vaultScope) else { return nil }
        guard pages.contains(where: { $0.id == cached.targetPageID }) else { return nil }
        return cached
    }

    /// 筛选当前知识页面，找到 30~90 天内最近修改的页面或冷页面作为主动召回靶标
    private func selectTargetPage(pages: [KnowledgePage]) throws -> KnowledgePage {
        let now = Date()
        let calendar = Calendar.current
        guard let longTermMin = calendar.date(byAdding: .day, value: -InsightConfig.longTermStaleWindowStartDays, to: now),
              let longTermMax = calendar.date(byAdding: .day, value: -InsightConfig.longTermStaleWindowEndDays, to: now) else {
            throw AppError.insight(L10n.Insight.dateCalculationFailed, code: InsightConfig.errorCode)
        }

        let candidates = pages.filter { $0.updatedAt >= longTermMin && $0.updatedAt <= longTermMax }
        // 改用确定性排序（按 updatedAt 升序）取最久未更新的页面，保证同一数据每次调用结果相同
        let sortedCandidates = candidates.sorted { $0.updatedAt < $1.updatedAt }
        let fallback = pages.sorted { $0.updatedAt < $1.updatedAt }.first
        guard let target = sortedCandidates.first ?? fallback else {
            throw AppError.insight(L10n.Dashboard.insight.addPagesFirst)
        }
        return target
    }

    /// 解析大语言模型返回的召回结果 JSON
    private func parseDailyRecapResponse(_ response: String, target: KnowledgePage) -> DailyRecap {
        // 用花括号配对方式提取第一个完整 JSON 对象，避免 firstIndex/lastIndex 在多个 JSON 场景下包含中间非 JSON 文本
        let jsonString = JSONExtractor.extractFirstJSONObject(from: response)

        if let jsonData = jsonString?.data(using: .utf8),
           let json = try? JSONDecoder().decode([String: String].self, from: jsonData) {
            return DailyRecap(
                targetPageID: target.id,
                targetPageTitle: target.title,
                insight: json["insight"] ?? response,
                suggestedConnection: json["suggestedConnection"] ?? ""
            )
        } else {
            return DailyRecap(
                targetPageID: target.id,
                targetPageTitle: target.title,
                insight: response,
                suggestedConnection: L10n.Dashboard.insight.recap.tip
            )
        }
    }

    /// 获取当前活跃 Vault 隔离标识（确保不同知识库的每日/每周洞察缓存互不串库）
    private func activeVaultScope() async -> String {
        let vaultID = await MainActor.run {
            @Dependency(\.vaultService) var vaultService: any VaultServiceProtocol
            return vaultService.currentVault?.id.uuidString
        }
        return vaultID ?? InsightConfig.defaultVaultScope
    }

    /// 构造按 Vault 隔离的每日见解缓存键
    internal static func buildDailyCacheKey(dateString: String, language: String, vaultScope: String) -> String {
        "\(AppConstants.Keys.Storage.dailyRecapPrefix)\(vaultScope)_\(dateString)_\(language)"
    }

    /// 构造按 Vault 隔离的每周洞察缓存键
    internal static func buildWeeklyCacheKey(year: Int, week: Int, language: String, vaultScope: String) -> String {
        "\(AppConstants.Keys.Storage.weeklyInsightPrefix)\(vaultScope)_\(year)_\(week)_\(language)"
    }

    private func cacheKey(vaultScope: String) -> String {
        let lang = Localized.currentLanguage
        let dateStr = DateFormatterFactory.shared.string(from: Date(), format: InsightConfig.cacheDateFormat)
        return Self.buildDailyCacheKey(dateString: dateStr, language: lang, vaultScope: vaultScope)
    }

    private func loadCachedDailyRecap(vaultScope: String) async -> DailyRecap? {
        await loadCached(DailyRecap.self, forKey: cacheKey(vaultScope: vaultScope))
    }

    private func saveCachedDailyRecap(_ recap: DailyRecap, vaultScope: String) async {
        await saveCached(recap, forKey: cacheKey(vaultScope: vaultScope))
    }

    private func weeklyCacheKey(vaultScope: String) -> String {
        let calendar = Calendar.current
        let comps = calendar.dateComponents([.yearForWeekOfYear, .weekOfYear], from: Date())
        let year = comps.yearForWeekOfYear ?? 1970
        let week = comps.weekOfYear ?? 1
        let lang = Localized.currentLanguage
        return Self.buildWeeklyCacheKey(year: year, week: week, language: lang, vaultScope: vaultScope)
    }

    private func loadCachedWeeklyInsight(vaultScope: String) async -> WeeklyInsight? {
        await loadCached(WeeklyInsight.self, forKey: weeklyCacheKey(vaultScope: vaultScope))
    }

    private func saveCachedWeeklyInsight(_ insight: WeeklyInsight, vaultScope: String) async {
        await saveCached(insight, forKey: weeklyCacheKey(vaultScope: vaultScope))
    }

    /// 过滤纯空白标签并按频次降序 + 名称升序确定性提取 Top N 关键词
    internal static func extractTopKeywords(from pages: [KnowledgePage], limit: Int = InsightConfig.topKeywordsCount) -> [String] {
        guard limit > 0 else { return [] }
        var tagFrequency: [String: Int] = [:]
        for page in pages {
            for rawTag in page.tags {
                let trimmed = rawTag.trimmingCharacters(in: .whitespacesAndNewlines)
                guard !trimmed.isEmpty else { continue }
                tagFrequency[trimmed, default: 0] += 1
            }
        }
        return tagFrequency.sorted { lhs, rhs in
            if lhs.value != rhs.value {
                return lhs.value > rhs.value
            }
            return lhs.key.localizedCaseInsensitiveCompare(rhs.key) == .orderedAscending
        }
        .prefix(limit)
        .map(\.key)
    }

    /// 泛型缓存读取辅助方法
    private func loadCached<T: Decodable>(_ type: T.Type, forKey key: String) async -> T? {
        @Dependency(\.keyStore) var keyStore: (any KeyStoreProtocol)?
        guard let keyStore else { return nil }
        let data = await MainActor.run { keyStore.data(forKey: key) }
        guard let data, let decoded = try? JSONDecoder().decode(T.self, from: data) else {
            return nil
        }
        return decoded
    }

    /// 泛型缓存写入辅助方法
    private func saveCached<T: Encodable>(_ value: T, forKey key: String) async {
        @Dependency(\.keyStore) var keyStore: (any KeyStoreProtocol)?
        guard let keyStore else { return }
        if let data = try? JSONEncoder().encode(value) {
            await MainActor.run { keyStore.set(data, forKey: key) }
        }
    }

    /// 生成最近一周的知识洞察 (仅在 forceRefresh 为 true 或无本地缓存时才向 AI 请求新周报)
    func generateWeeklyInsight(pages: [KnowledgePage], llmService: any LLMServiceProtocol, forceRefresh: Bool = false) async throws -> WeeklyInsight {
        let capturedVaultScope = await activeVaultScope()
        if !forceRefresh,
           let cached = await loadCachedWeeklyInsight(vaultScope: capturedVaultScope),
           !(pages.isEmpty && cached.totalNewPages > 0) {
            return cached
        }

        updateStatus(L10n.AI.Status.synthesizing)
        let calendar = Calendar.current
        let lastWeek = calendar.date(byAdding: .day, value: -InsightConfig.weeklyDays, to: Date()) ?? Date()

        let newPages = pages.filter { $0.createdAt >= lastWeek }
        let newTitles = newPages.map { $0.title }.joined(separator: ", ")

        let prompt = L10n.Dashboard.insight.weekly.prompt(newTitles)

        let summary = try await llmService.generate(prompt: prompt, systemPrompt: L10n.Dashboard.insight.weekly.systemPrompt)
        let keywords = Self.extractTopKeywords(from: newPages, limit: InsightConfig.topKeywordsCount)

        let dateRange = "\(DateFormatterFactory.shared.string(from: lastWeek, dateStyle: .medium, timeStyle: .none, locale: Locale(identifier: Localized.currentLanguage))) - \(DateFormatterFactory.shared.string(from: Date(), dateStyle: .medium, timeStyle: .none, locale: Locale(identifier: Localized.currentLanguage)))"

        let insight = WeeklyInsight(
            dateRange: dateRange,
            totalNewPages: newPages.count,
            topKeywords: keywords,
            aiSummary: summary,
            growthTraction: newPages.count > InsightConfig.explosiveGrowthThreshold ? L10n.Dashboard.insight.growth.explosive : L10n.Dashboard.insight.growth.steady
        )

        if await activeVaultScope() == capturedVaultScope {
            await saveCachedWeeklyInsight(insight, vaultScope: capturedVaultScope)
        }
        return insight
    }

    private func updateStatus(_ text: String) {
        Task { @MainActor in
            @Dependency(\.taskCenter) var taskCenter: TaskCenter
            taskCenter.updateLatestStatus(text)
        }
    }
}

// MARK: - DependencyKey

enum KnowledgeInsightServiceKey: DependencyKey {
    static var liveValue: KnowledgeInsightService { ServiceContainer.shared.resolve(KnowledgeInsightService.self) }

    static var testValue: KnowledgeInsightService {
        ServiceContainer.shared.resolveOptional(KnowledgeInsightService.self) ?? KnowledgeInsightService()
    }
    static var previewValue: KnowledgeInsightService { testValue }
}

extension DependencyValues {
    var knowledgeInsightService: KnowledgeInsightService {
        get { self[KnowledgeInsightServiceKey.self] }
        set { self[KnowledgeInsightServiceKey.self] = newValue }
    }
}
