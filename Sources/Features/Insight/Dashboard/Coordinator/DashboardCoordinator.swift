//
//  DashboardCoordinator.swift
//  ZhiYu
//
//  Created by Antigravity on 2026/05/23.
//  Copyright © 2026 WangChong. All rights reserved.
//
//  系统层级：[L2] 业务功能层
//  核心职责：负责 Dashboard 业务流的导航路由与协作管理。
//
import SwiftUI
import UFPCore
import Observation
import Dependencies

@MainActor
@Observable
final class DashboardCoordinator {
    // ── 状态属性 ──
    var tags: [(tag: String, count: Int)] = []
    var totalLinks = 0
    var densityData: [DensityInfo] = []
    var isCalculating = false
    
    // ── AI 洞察状态（由 Observable 追踪，确保 UI 响应式更新） ──
    /// 是否正在生成每日灵感见解
    var isGeneratingInsights = false
    /// 当前缓存在内存中的每日灵感数据
    var dailyRecap: KnowledgeInsightService.DailyRecap?
    
    // ── 基础设施依赖 ──
    @ObservationIgnored @Dependency(\.aiInsightStore) private var aiStore: AIInsightStore
    @ObservationIgnored @Dependency(\.logger) private var logger: any LoggerProtocol

    /// Dashboard 配置常量
    private enum DashboardConfig {
        /// 密度数据 Top N 条数
        static let densityTopN: Int = 5
    }

    init() {}

    // ── 业务动作 ──

    /// 刷新所有统计数据与 AI 洞察（防并发重入，并通过 defer 确保异常/取消时复位 isCalculating）
    func refreshAll(store: AppStore) async {
        guard !Task.isCancelled, !isCalculating else { return }
        isCalculating = true
        defer { isCalculating = false }
        updateTags(store: store)
        guard !Task.isCancelled else { return }
        await calculateStats(store: store)
        guard !Task.isCancelled else { return }
        await refreshInsights()
    }

    /// 仅触发 AI 洞察刷新并同步追踪状态
    func refreshInsights() async {
        // 同步启动生成状态，defer 确保异常时也能重置
        self.isGeneratingInsights = true
        defer {
            // 将底层状态实时同步至本地追踪属性，触发 UI 重新渲染
            self.dailyRecap = aiStore.dailyRecap
            self.isGeneratingInsights = aiStore.isGeneratingDailyRecap
        }

        // 异步调用底层 AI 洞察商店的生成动作
        await aiStore.generateDailyRecap(forceRefresh: false)
    }

    /// 计算知识库核心统计指标（反链、密度等）
    func calculateStats(store: AppStore) async {
        let pages = store.pages
        guard !pages.isEmpty else {
            self.totalLinks = 0
            self.densityData = []
            return
        }
        
        // 1. 计算反链地图（按 trim + lowercase 归一化，对齐 LintService 双链匹配语义）
        var backlinkMap: [String: Int] = [:]
        for page in pages {
            for link in page.outgoingLinks {
                let normalizedLink = Self.normalizedLinkKey(link)
                guard !normalizedLink.isEmpty else { continue }
                backlinkMap[normalizedLink, default: 0] += 1
            }
        }
        
        // 2. 计算总链接数
        let links = pages.reduce(0) { $0 + $1.outgoingLinks.count }
        
        // 3. 计算重要度 (In + Out) Top N 密度数据（同分按标题字母序确定性排序）
        let density = pages.map { page in
            let normalizedTitle = Self.normalizedLinkKey(page.title)
            let inbound = normalizedTitle.isEmpty ? 0 : backlinkMap[normalizedTitle, default: 0]
            let outbound = page.outgoingLinks.count
            return DensityInfo(name: page.title, inbound: Double(inbound), outbound: Double(outbound))
        }
        .sorted { lhs, rhs in
            let lhsScore = lhs.inbound + lhs.outbound
            let rhsScore = rhs.inbound + rhs.outbound
            if lhsScore != rhsScore {
                return lhsScore > rhsScore
            }
            return lhs.name.localizedCaseInsensitiveCompare(rhs.name) == .orderedAscending
        }
        .prefix(DashboardConfig.densityTopN)
        .map { $0 }

        // 更新状态
        self.totalLinks = links
        self.densityData = density

        logger.debug("[Dashboard] totalLinks=\(links) densityCount=\(density.count)")
    }

    /// 聚合标签分布（过滤纯空白标签，同频按标签名确定性排序）
    func updateTags(store: AppStore) {
        var dict: [String: Int] = [:]
        for page in store.pages {
            for tag in page.getAllTags() {
                let trimmed = tag.trimmingCharacters(in: .whitespacesAndNewlines)
                guard !trimmed.isEmpty else { continue }
                dict[trimmed, default: 0] += 1
            }
        }
        self.tags = dict
            .map { (tag: $0.key, count: $0.value) }
            .sorted { lhs, rhs in
                if lhs.count != rhs.count {
                    return lhs.count > rhs.count
                }
                return lhs.tag.localizedCaseInsensitiveCompare(rhs.tag) == .orderedAscending
            }
    }

    private static func normalizedLinkKey(_ raw: String) -> String {
        raw.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
    }
}
