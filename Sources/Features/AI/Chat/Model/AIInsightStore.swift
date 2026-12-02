//
//  AIInsightStore.swift
//  ZhiYu
//
//  Created by Antigravity on 2026/05/23.
//  Copyright © 2026 WangChong. All rights reserved.
//
//  系统层级：[L2] 业务功能层
//  核心职责：AI 对话功能：多轮对话、流式响应、聊天历史管理。
//
import Foundation
import UFPCore
import Observation
import Combine
import Dependencies

/// AI 洞察存储，管理全库级别的统计与分析结论。
@MainActor
@Observable
public final class AIInsightStore {
    
    public struct InsightMetric: Identifiable, Sendable {
        public let id = UUID()
        public let label: String
        public let value: String
        public let icon: String
        public let trend: Double?
        
        public init(label: String, value: String, icon: String, trend: Double? = nil) {
            self.label = label
            self.value = value
            self.icon = icon
            self.trend = trend
        }
    }

    // ── 洞察与报告 ──
    var weeklyInsight: KnowledgeInsightService.WeeklyInsight?
    var dailyRecap: KnowledgeInsightService.DailyRecap?
    var isGeneratingDailyRecap = false

    // ── 统计指标 (从 AppStore 下沉) ──
    public var brokenLinkCount: Int = 0
    public var orphanPageCount: Int = 0
    public var totalConnectionCount: Int = 0
    public var sourceCount: Int = 0
    public var entityCount: Int = 0
    public var conceptCount: Int = 0
    public var growthSeries: [AppStore.KnowledgeGrowthPoint] = []

    private enum InsightStoreConstants {
        static let growthWindowDays: Int = 7
        static let initialGeneration: UInt64 = 0
        static let generationStep: UInt64 = 1
    }

    @ObservationIgnored private var vaultGeneration: UInt64 = InsightStoreConstants.initialGeneration
    @ObservationIgnored private var cancellables = Set<AnyCancellable>()
    @ObservationIgnored @Dependency(\.knowledgeInsightService) private var insightService: KnowledgeInsightService
    @ObservationIgnored @Dependency(\.llmService) private var llmService: any LLMServiceProtocol
    @ObservationIgnored @Dependency(\.pageStoreCapabilities) private var pageStore: any AnyPageStoreCapabilities
    @ObservationIgnored @Dependency(\.logger) private var logger: any LoggerProtocol

    public init() {
        AppEventBus.shared.subscribeClearAllData { [weak self] in
            self?.clearAll()
        }
        .store(in: &cancellables)

        NotificationCenter.default.publisher(for: .vaultWillSwitch)
            .sink { [weak self] _ in
                self?.clearAll()
            }
            .store(in: &cancellables)
    }

    /// 切库或清库时清空所有统计与 AI 洞察缓存，并递增代际令牌阻断在途旧请求回写
    public func clearAll() {
        vaultGeneration &+= InsightStoreConstants.generationStep
        weeklyInsight = nil
        dailyRecap = nil
        isGeneratingDailyRecap = false
        brokenLinkCount = 0
        orphanPageCount = 0
        totalConnectionCount = 0
        sourceCount = 0
        entityCount = 0
        conceptCount = 0
        growthSeries = []
    }

    /// 更新全局统计指标
    public func updateStatistics() async {
        let capturedGeneration = vaultGeneration
        let pages = await pageStore.pages
        guard vaultGeneration == capturedGeneration, !Task.isCancelled else { return }
        
        self.sourceCount = pages.filter { $0.pageType == .source }.count
        self.entityCount = pages.filter { $0.pageType == .entity }.count
        self.conceptCount = pages.filter { $0.pageType == .concept }.count
        self.totalConnectionCount = pages.reduce(0) { $0 + $1.outgoingLinks.count }
        
        // 模拟增长曲线 (基于创建时间)
        calculateGrowthSeries(pages: pages)
    }

    private func calculateGrowthSeries(pages: [KnowledgePage]) {
        let calendar = Calendar.current
        let todayStart = calendar.startOfDay(for: Date())
        guard let windowStart = calendar.date(byAdding: .day, value: -InsightStoreConstants.growthWindowDays, to: todayStart) else {
            self.growthSeries = []
            return
        }
        var dailyCounts: [Date: Int] = [:]
        
        for page in pages {
            let day = calendar.startOfDay(for: page.createdAt)
            dailyCounts[day, default: 0] += 1
        }
        
        // 转换为连续的增长点 (包含最近 7 天整天)
        var series: [AppStore.KnowledgeGrowthPoint] = []
        var runningTotal = 0
        
        let sortedDays = dailyCounts.keys.sorted()
        for day in sortedDays {
            runningTotal += dailyCounts[day] ?? 0
            if day >= windowStart {
                series.append(AppStore.KnowledgeGrowthPoint(date: day, count: runningTotal))
            }
        }
        
        self.growthSeries = series
    }

    // MARK: - 周报业务

    /// 生成WeeklyInsight（带切库代际守卫防止旧库周报污染新库）
    /// - Parameter forceRefresh: force刷新
    func generateWeeklyInsight(forceRefresh: Bool = false) async {
        let capturedGeneration = vaultGeneration
        let pages = await pageStore.pages
        guard vaultGeneration == capturedGeneration, !Task.isCancelled else { return }
        do {
            let insight = try await insightService.generateWeeklyInsight(pages: pages, llmService: llmService, forceRefresh: forceRefresh)
            guard vaultGeneration == capturedGeneration, !Task.isCancelled else { return }
            self.weeklyInsight = insight
        } catch {
            logger.addLog(action: .aiscanFailed, target: FeatureConstants.LogTarget.weeklyInsight, details: error.localizedDescription)
        }
    }

    /// 生成DailyRecap（防并发重入，带切库代际守卫）
    /// - Parameter forceRefresh: force刷新
    func generateDailyRecap(forceRefresh: Bool = false) async {
        guard !isGeneratingDailyRecap else { return }
        let capturedGeneration = vaultGeneration
        isGeneratingDailyRecap = true
        defer {
            if vaultGeneration == capturedGeneration {
                isGeneratingDailyRecap = false
            }
        }
        
        let pages = await pageStore.pages
        guard vaultGeneration == capturedGeneration, !Task.isCancelled else { return }
        do {
            let recap = try await insightService.generateDailyRecap(pages: pages, llmService: llmService, forceRefresh: forceRefresh)
            guard vaultGeneration == capturedGeneration, !Task.isCancelled else { return }
            self.dailyRecap = recap
        } catch {
            logger.addLog(action: .aiscanFailed, target: FeatureConstants.LogTarget.dailyRecap, details: error.localizedDescription)
        }
    }
}

// MARK: - DependencyKey

public enum AIInsightStoreKey: DependencyKey {
    nonisolated public static var liveValue: AIInsightStore { ServiceContainer.shared.resolve(AIInsightStore.self) }

    nonisolated public static var testValue: AIInsightStore {
        ServiceContainer.shared.resolveOptional(AIInsightStore.self)
            ?? runOnMainSync { AIInsightStore() }
    }
    nonisolated public static var previewValue: AIInsightStore { testValue }
}

extension DependencyValues {
    nonisolated public var aiInsightStore: AIInsightStore {
        get { self[AIInsightStoreKey.self] }
        set { self[AIInsightStoreKey.self] = newValue }
    }
}
