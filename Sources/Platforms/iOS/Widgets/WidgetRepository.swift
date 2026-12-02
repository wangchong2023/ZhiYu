//
//  WidgetRepository.swift
//  ZhiYu
//
//  Created by Antigravity on 2026/06/10.
//  Copyright © 2026 WangChong. All rights reserved.
//
//  系统层级：[Shared] 平台适配层
//  核心职责：Widget Extension 专用 Repository，从 App Group JSON 快照读取数据。
//           遵循 Model (WidgetModels) + Repository 模式。
//

import Foundation

/// Widget 专用数据仓储
enum WidgetRepository {

    // MARK: - 路径解析

    private static let appGroupID = AppConstants.Storage.appGroupIdentifier

    private static var groupURL: URL? {
        FileManager.default.containerURL(forSecurityApplicationGroupIdentifier: appGroupID)
    }

    private static var widgetStatsURL: URL? {
        groupURL?.appendingPathComponent(AppConstants.Storage.widgetStatsFileName)
    }

    // MARK: - 快照解码辅助

    /// 从 App Group 共享存储读取并解码 WidgetStatsSnapshot
    /// - Returns: 解码成功返回快照，失败返回 nil
    private static func decodeSnapshot() -> WidgetStatsSnapshot? {
        guard let url = widgetStatsURL,
              let data = try? Data(contentsOf: url),
              let snapshot = try? JSONDecoder().decode(WidgetStatsSnapshot.self, from: data) else {
            return nil
        }
        return snapshot
    }

    // MARK: - 纯函数快照规范化辅助（便于单测覆盖负数与空白回退边界）

    internal static func stats(from snapshot: WidgetStatsSnapshot?) -> WidgetStats {
        guard let snapshot else {
            return WidgetStats(pageCount: 0, linkCount: 0, tagCount: 0)
        }
        return WidgetStats(
            pageCount: max(0, snapshot.pageCount),
            linkCount: max(0, snapshot.linkCount),
            tagCount: max(0, snapshot.tagCount)
        )
    }

    internal static func recentPages(from snapshot: WidgetStatsSnapshot?, limit: Int) -> [WidgetRecentPage] {
        guard limit > 0, let snapshot else {
            return []
        }
        return Array(snapshot.recentPages.prefix(limit))
    }

    internal static func dailyInsight(from snapshot: WidgetStatsSnapshot?) -> WidgetDailyInsight {
        guard let snapshot else {
            return WidgetDailyInsight(
                title: WidgetL10n.llmWikiChunking,
                content: WidgetL10n.llmWikiDescription,
                flashThoughtSummary: WidgetL10n.flashThoughtSub
            )
        }
        return WidgetDailyInsight(
            title: nonBlank(snapshot.dailyInsightTitle, fallback: WidgetL10n.llmWikiChunking),
            content: nonBlank(snapshot.dailyInsightContent, fallback: WidgetL10n.llmWikiDescription),
            flashThoughtSummary: nonBlank(snapshot.flashThoughtSummary, fallback: WidgetL10n.flashThoughtSub)
        )
    }

    private static func nonBlank(_ value: String?, fallback: String) -> String {
        guard let trimmed = value?.trimmingCharacters(in: .whitespacesAndNewlines), !trimmed.isEmpty else {
            return fallback
        }
        return trimmed
    }

    // MARK: - 查询 API（从 App Group JSON 快照读取，由主 App 写入）

    static func fetchStats() async -> WidgetStats {
        stats(from: decodeSnapshot())
    }

    static func fetchRecentPages(limit: Int = 3) async -> [WidgetRecentPage] {
        recentPages(from: decodeSnapshot(), limit: limit)
    }

    static func fetchDailyInsight() async -> WidgetDailyInsight {
        dailyInsight(from: decodeSnapshot())
    }

    static func fetchDistribution() async -> WidgetDistributionStats {
        guard let snapshot = decodeSnapshot() else {
            return WidgetDistributionStats.from(distribution: nil)
        }
        return WidgetDistributionStats.from(distribution: snapshot.distribution)
    }
}
